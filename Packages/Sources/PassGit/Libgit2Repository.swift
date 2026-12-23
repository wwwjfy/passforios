//
//  Libgit2Repository.swift
//  PassGit
//
//  Created by Mingshen Sun on 1/25/25.
//  Copyright © 2025 Bob Sun. All rights reserved.
//

import Foundation
import Libgit2
import PassCore

/// `GitRepository` backed by the C API of libgit2. See Libgit2.swift for the conversions and callbacks.
final class Libgit2Repository: GitRepository {
    private let repository: OpaquePointer
    private var branchName = "master"

    init(with localDir: URL) throws {
        guard FileManager.default.fileExists(atPath: localDir.path) else {
            throw AppError.repositoryNotSet
        }
        initializeLibgit2()
        var repository: OpaquePointer?
        try gitTry(git_repository_open(&repository, localDir.path))
        guard let repository else {
            throw AppError.repositoryNotSet
        }
        self.repository = repository
        if let currentBranchName = try? currentBranchName() {
            self.branchName = currentBranchName
        }
    }

    init(
        from remoteURL: URL,
        to workingDir: URL,
        branchName: String,
        options: GitCredentialOptions,
        transferProgressBlock: @escaping TransferProgressHandler,
        checkoutProgressBlock: @escaping CheckoutProgressHandler
    ) throws {
        initializeLibgit2()
        let context = GitCallbackContext(options: options, transferProgress: transferProgressBlock)
        var cloneOptions = git_clone_options()
        try gitTry(git_clone_options_init(&cloneOptions, UInt32(GIT_CLONE_OPTIONS_VERSION)))
        cloneOptions.fetch_opts = try gitFetchOptions(context: context)
        cloneOptions.checkout_opts = try gitCheckoutOptions(strategy: GIT_CHECKOUT_SAFE)

        var repository: OpaquePointer?
        try withExtendedLifetime(context) {
            try gitTry(git_clone(&repository, remoteURL.absoluteString, workingDir.path, &cloneOptions))
        }
        guard let repository else {
            throw AppError.repositoryNotSet
        }
        self.repository = repository
        self.branchName = branchName
        guard !isHeadUnborn else {
            return
        }
        if try currentBranchName() != branchName {
            try checkoutAndChangeBranch(branchName: branchName, progressBlock: checkoutProgressBlock)
        }
    }

    deinit {
        git_repository_free(repository)
    }

    /// Creates an empty non-bare repository at `url`.
    static func initializeEmpty(at url: URL) throws {
        initializeLibgit2()
        var repository: OpaquePointer?
        try gitTry(git_repository_init(&repository, url.path, 0))
        git_repository_free(repository)
    }

    // MARK: - Branches

    private var isHeadUnborn: Bool {
        git_repository_head_unborn(repository) == 1
    }

    /// Fails if HEAD is detached.
    private func currentBranchName() throws -> String {
        var head: OpaquePointer?
        try gitTry(git_repository_head(&head, repository))
        defer { git_reference_free(head) }
        var name: UnsafePointer<CChar>?
        try gitTry(git_branch_name(&name, head))
        guard let branchName = gitString(name) else {
            throw AppError.repositoryNotSet
        }
        return branchName
    }

    func checkoutAndChangeBranch(branchName: String, progressBlock: @escaping CheckoutProgressHandler) throws {
        var localBranch: OpaquePointer?
        if git_branch_lookup(&localBranch, repository, branchName, GIT_BRANCH_LOCAL) != 0 {
            localBranch = try createTrackingBranch(named: branchName)
        }
        defer { git_reference_free(localBranch) }

        var commit: OpaquePointer?
        try gitTry(git_reference_peel(&commit, localBranch, GIT_OBJECT_COMMIT))
        defer { git_commit_free(commit) }
        try forceCheckout(commit: commit, context: GitCallbackContext(checkoutProgress: progressBlock))
        try gitTry(git_repository_set_head(repository, git_reference_name(localBranch)))
        self.branchName = branchName
    }

    /// Branches off the remote branch of the same name. The caller has to free the result.
    private func createTrackingBranch(named branchName: String) throws -> OpaquePointer? {
        var target = try remoteBranchTarget(branchName: branchName)
        var commit: OpaquePointer?
        try gitTry(git_commit_lookup(&commit, repository, &target))
        defer { git_commit_free(commit) }
        var branch: OpaquePointer?
        try gitTry(git_branch_create(&branch, repository, branchName, commit, 0))
        do {
            try gitTry(git_branch_set_upstream(branch, "origin/\(branchName)"))
        } catch {
            git_reference_free(branch)
            throw error
        }
        return branch
    }

    private func remoteBranchTarget(branchName: String) throws -> git_oid {
        let remoteBranchName = "origin/\(branchName)"
        var remoteBranch: OpaquePointer?
        defer { git_reference_free(remoteBranch) }
        guard git_branch_lookup(&remoteBranch, repository, remoteBranchName, GIT_BRANCH_REMOTE) == 0,
              let target = git_reference_target(remoteBranch) else {
            throw AppError.repositoryRemoteBranchNotFound(branchName: remoteBranchName)
        }
        return target.pointee
    }

    /// Makes the index and the working tree match `commit`, without moving HEAD.
    private func forceCheckout(commit: OpaquePointer?, context: GitCallbackContext? = nil) throws {
        var options = try gitCheckoutOptions(strategy: GIT_CHECKOUT_FORCE, context: context)
        try withExtendedLifetime(context) {
            try gitTry(git_checkout_tree(repository, commit, &options))
        }
    }

    // MARK: - Remote operations

    func pull(options: GitCredentialOptions, signature: GitSignature, transferProgressBlock: @escaping TransferProgressHandler) throws {
        try withOrigin { remote in
            let context = GitCallbackContext(options: options, transferProgress: transferProgressBlock)
            var fetchOptions = try gitFetchOptions(context: context)
            try withExtendedLifetime(context) {
                try gitTry(git_remote_fetch(remote, nil, &fetchOptions, nil))
            }
        }
        try mergeUpstream(signature: signature)
    }

    func push(options: GitCredentialOptions, transferProgressBlock: @escaping PushProgressHandler) throws {
        let reference = try "refs/heads/\(currentBranchName())"
        let context = GitCallbackContext(options: options, pushProgress: transferProgressBlock)
        try withOrigin { remote in
            var pushOptions = try gitPushOptions(context: context)
            try "\(reference):\(reference)".withCString { refspec in
                var refspecs: [UnsafeMutablePointer<CChar>?] = [UnsafeMutablePointer(mutating: refspec)]
                try refspecs.withUnsafeMutableBufferPointer { buffer in
                    var array = git_strarray(strings: buffer.baseAddress, count: buffer.count)
                    try withExtendedLifetime(context) {
                        try gitTry(git_remote_push(remote, &array, &pushOptions))
                    }
                }
            }
        }
        if context.isPushRejected {
            throw AppError.gitPushNotSuccessful
        }
    }

    private func withOrigin(_ body: (OpaquePointer?) throws -> Void) throws {
        var remote: OpaquePointer?
        try gitTry(git_remote_lookup(&remote, repository, "origin"))
        defer { git_remote_free(remote) }
        try body(remote)
    }

    /// Merges the fetched upstream of the current branch. The merge is done in memory, so a conflict leaves the
    /// repository and the working tree as they were.
    private func mergeUpstream(signature: GitSignature) throws {
        var head: OpaquePointer?
        try gitTry(git_repository_head(&head, repository))
        defer { git_reference_free(head) }
        var upstream: OpaquePointer?
        try gitTry(git_branch_upstream(&upstream, head))
        defer { git_reference_free(upstream) }
        var upstreamCommit: OpaquePointer?
        try gitTry(git_reference_peel(&upstreamCommit, upstream, GIT_OBJECT_COMMIT))
        defer { git_commit_free(upstreamCommit) }

        let analysis = try mergeAnalysis(of: upstream)
        if analysis.rawValue & GIT_MERGE_ANALYSIS_UP_TO_DATE.rawValue != 0 {
            return
        }
        if analysis.rawValue & GIT_MERGE_ANALYSIS_FASTFORWARD.rawValue != 0 {
            try move(branch: head, to: upstreamCommit, logMessage: "pull: Fast-forward")
            return
        }

        var headCommit: OpaquePointer?
        try gitTry(git_reference_peel(&headCommit, head, GIT_OBJECT_COMMIT))
        defer { git_commit_free(headCommit) }
        let mergeCommit = try createMergeCommit(of: headCommit, and: upstreamCommit, signature: signature)
        defer { git_commit_free(mergeCommit) }
        try move(branch: head, to: mergeCommit, logMessage: "pull: Merge")
    }

    private func mergeAnalysis(of reference: OpaquePointer?) throws -> git_merge_analysis_t {
        var annotatedCommit: OpaquePointer?
        try gitTry(git_annotated_commit_from_ref(&annotatedCommit, repository, reference))
        defer { git_annotated_commit_free(annotatedCommit) }
        var analysis = git_merge_analysis_t(0)
        var preference = git_merge_preference_t(0)
        var heads = [annotatedCommit]
        try gitTry(git_merge_analysis(&analysis, &preference, repository, &heads, heads.count))
        return analysis
    }

    /// Checks out `commit` and points `branch` to it. When the checkout fails partway or the branch cannot be moved, the
    /// working tree is checked out back to the branch's commit, so it never holds a tree the branch does not point to.
    private func move(branch: OpaquePointer?, to commit: OpaquePointer?, logMessage: String) throws {
        var currentCommit: OpaquePointer?
        try gitTry(git_reference_peel(&currentCommit, branch, GIT_OBJECT_COMMIT))
        defer { git_commit_free(currentCommit) }
        var movedBranch: OpaquePointer?
        do {
            try forceCheckout(commit: commit)
            try gitTry(git_reference_set_target(&movedBranch, branch, git_commit_id(commit), logMessage))
        } catch {
            try? forceCheckout(commit: currentCommit)
            throw error
        }
        git_reference_free(movedBranch)
    }

    /// Creates a commit that no branch refers to yet. The caller has to free the result.
    private func createMergeCommit(of ours: OpaquePointer?, and theirs: OpaquePointer?, signature: GitSignature) throws -> OpaquePointer? {
        var index: OpaquePointer?
        try gitTry(git_merge_commits(&index, repository, ours, theirs, nil))
        defer { git_index_free(index) }
        if git_index_has_conflicts(index) == 1 {
            throw GitMergeConflictError(paths: conflictedPaths(in: index))
        }
        var treeID = git_oid()
        try gitTry(git_index_write_tree_to(&treeID, index, repository))
        return try createCommit(
            treeID: treeID,
            message: "Merge branch '\(branchName)'",
            signature: signature,
            parents: [ours, theirs],
            updating: nil
        )
    }

    private func conflictedPaths(in index: OpaquePointer?) -> [String] {
        var iterator: OpaquePointer?
        guard git_index_conflict_iterator_new(&iterator, index) == 0 else {
            return []
        }
        defer { git_index_conflict_iterator_free(iterator) }
        var paths = [String]()
        var ancestor: UnsafePointer<git_index_entry>?
        var ours: UnsafePointer<git_index_entry>?
        var theirs: UnsafePointer<git_index_entry>?
        while git_index_conflict_next(&ancestor, &ours, &theirs, iterator) == 0 {
            if let path = gitString((ours ?? theirs ?? ancestor)?.pointee.path) {
                paths.append(path)
            }
        }
        return paths
    }

    // MARK: - Working tree

    private func url(of path: String) throws -> URL {
        guard let workingDirectory = gitString(git_repository_workdir(repository)) else {
            throw AppError.repositoryNotSet
        }
        return URL(fileURLWithPath: workingDirectory).appendingPathComponent(path)
    }

    func add(path: String) throws {
        try updateIndex { index in
            try gitTry(git_index_add_bypath(index, path))
        }
    }

    func rm(path: String) throws {
        let url = try url(of: path)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        try updateIndex { index in
            try gitTry(git_index_remove_bypath(index, path))
        }
    }

    func mv(from: String, to: String) throws {
        try FileManager.default.moveItem(at: url(of: from), to: url(of: to))
        try updateIndex { index in
            try gitTry(git_index_add_bypath(index, to))
            try gitTry(git_index_remove_bypath(index, from))
        }
    }

    private func withIndex<T>(_ body: (OpaquePointer?) throws -> T) throws -> T {
        var index: OpaquePointer?
        try gitTry(git_repository_index(&index, repository))
        defer { git_index_free(index) }
        return try body(index)
    }

    private func updateIndex(_ change: (OpaquePointer?) throws -> Void) throws {
        try withIndex { index in
            try change(index)
            try gitTry(git_index_write(index))
        }
    }

    // MARK: - Commits

    func commit(signature: GitSignature, message: String) throws -> GitCommit {
        let treeID = try withIndex { index in
            var treeID = git_oid()
            try gitTry(git_index_write_tree(&treeID, index))
            return treeID
        }
        var parent: OpaquePointer?
        defer { git_commit_free(parent) }
        if !isHeadUnborn {
            var head: OpaquePointer?
            try gitTry(git_repository_head(&head, repository))
            defer { git_reference_free(head) }
            try gitTry(git_reference_peel(&parent, head, GIT_OBJECT_COMMIT))
        }
        let commit = try createCommit(
            treeID: treeID,
            message: message,
            signature: signature,
            parents: parent == nil ? [] : [parent],
            updating: "HEAD"
        )
        defer { git_commit_free(commit) }
        guard let commit else {
            throw AppError.gitCommit
        }
        return GitCommit(commit)
    }

    /// The caller has to free the result.
    private func createCommit(
        treeID: git_oid,
        message: String,
        signature: GitSignature,
        parents: [OpaquePointer?],
        updating reference: String?
    ) throws -> OpaquePointer? {
        var treeID = treeID
        var tree: OpaquePointer?
        try gitTry(git_tree_lookup(&tree, repository, &treeID))
        defer { git_tree_free(tree) }
        var parents = parents
        var commitID = git_oid()
        try signature.withLibgit2Signature { signature in
            try gitTry(git_commit_create(&commitID, repository, reference, signature, signature, nil, message, tree, parents.count, &parents))
        }
        var commit: OpaquePointer?
        try gitTry(git_commit_lookup(&commit, repository, &commitID))
        return commit
    }

    func getRecentCommits(count: Int) throws -> [GitCommit] {
        var commits = [GitCommit]()
        try walkCommits { commit in
            if commits.count < count {
                commits.append(GitCommit(commit))
            }
            return commits.count < count
        }
        return commits
    }

    func getLocalCommits() throws -> [GitCommit] {
        var commits = [GitCommit]()
        try walkCommits(hiding: remoteBranchTarget(branchName: branchName)) { commit in
            commits.append(GitCommit(commit))
            return true
        }
        return commits
    }

    func numberOfCommits() -> Int {
        var count = 0
        try? walkCommits { _ in
            count += 1
            return true
        }
        return count
    }

    func reset() throws {
        guard let oldestLocalCommit = try getLocalCommits().last else {
            return
        }
        var oldestLocalCommitID = git_oid()
        try gitTry(git_oid_fromstr(&oldestLocalCommitID, oldestLocalCommit.sha))
        var commit: OpaquePointer?
        try gitTry(git_commit_lookup(&commit, repository, &oldestLocalCommitID))
        defer { git_commit_free(commit) }
        guard git_commit_parentcount(commit) == 1 else {
            throw AppError.gitReset
        }
        var newHead: OpaquePointer?
        try gitTry(git_commit_parent(&newHead, commit, 0))
        defer { git_commit_free(newHead) }
        try gitTry(git_reset(repository, newHead, GIT_RESET_HARD, nil))
    }

    /// The date of the newest commit in which the file differs from all of the commit's parents.
    func lastCommitDate(path: String) throws -> Date {
        var date: Date?
        try walkCommits { commit in
            guard let objectID = try objectID(of: path, in: commit) else {
                return true
            }
            for index in 0 ..< git_commit_parentcount(commit) {
                var parent: OpaquePointer?
                try gitTry(git_commit_parent(&parent, commit, index))
                defer { git_commit_free(parent) }
                if let parent, try self.objectID(of: path, in: parent) == objectID {
                    return true
                }
            }
            date = Date(timeIntervalSince1970: TimeInterval(git_commit_time(commit)))
            return false
        }
        guard let date else {
            throw AppError.readingFile(fileName: path)
        }
        return date
    }

    /// Calls `body` with the commits reachable from HEAD but not from `hidden`, newest first, until it returns `false`.
    private func walkCommits(hiding hidden: git_oid? = nil, body: (OpaquePointer) throws -> Bool) throws {
        var walker: OpaquePointer?
        try gitTry(git_revwalk_new(&walker, repository))
        defer { git_revwalk_free(walker) }
        try gitTry(git_revwalk_push_head(walker))
        if var hidden {
            // Keeps parents behind their children whatever the commit times are. It loads all commits of the walk first.
            try gitTry(git_revwalk_sorting(walker, GIT_SORT_TOPOLOGICAL.rawValue | GIT_SORT_TIME.rawValue))
            try gitTry(git_revwalk_hide(walker, &hidden))
        }
        var commitID = git_oid()
        while git_revwalk_next(&commitID, walker) == 0 {
            var commit: OpaquePointer?
            try gitTry(git_commit_lookup(&commit, repository, &commitID))
            defer { git_commit_free(commit) }
            guard let commit, try body(commit) else {
                return
            }
        }
    }

    /// Identifies the content of the file in `commit`, or `nil` when the commit does not have it.
    private func objectID(of path: String, in commit: OpaquePointer) throws -> Data? {
        var tree: OpaquePointer?
        try gitTry(git_commit_tree(&tree, commit))
        defer { git_tree_free(tree) }
        var entry: OpaquePointer?
        guard git_tree_entry_bypath(&entry, tree, path) == 0 else {
            return nil
        }
        defer { git_tree_entry_free(entry) }
        return git_tree_entry_id(entry).map { withUnsafeBytes(of: $0.pointee.id) { Data($0) } }
    }
}
