//
//  ObjectiveGitRepository.swift
//  PassGit
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation
import ObjectiveGit
import PassCore

/// `GitRepository` backed by ObjectiveGit. The only place that may use ObjectiveGit types.
final class ObjectiveGitRepository: GitRepository {
    let repository: GTRepository
    var branchName: String = "master"

    init(with localDir: URL) throws {
        guard FileManager.default.fileExists(atPath: localDir.path) else {
            throw AppError.repositoryNotSet
        }
        try self.repository = GTRepository(url: localDir)
        if let currentBranchName = try? repository.currentBranch().name {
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
        self.repository = try GTRepository.clone(
            from: remoteURL,
            toWorkingDirectory: workingDir,
            options: options.objectiveGitOptions,
            transferProgressBlock: Self.objectiveGitBlock(transferProgressBlock)
        )
        self.branchName = branchName
        guard !repository.isHEADUnborn else {
            return
        }
        if (try repository.currentBranch().name) != branchName {
            try checkoutAndChangeBranch(branchName: branchName, progressBlock: checkoutProgressBlock)
        }
    }

    /// Creates an empty non-bare repository at `url`.
    static func initializeEmpty(at url: URL) throws {
        _ = try GTRepository.initializeEmpty(atFileURL: url, options: nil)
    }

    func checkoutAndChangeBranch(branchName: String, progressBlock: @escaping CheckoutProgressHandler) throws {
        self.branchName = branchName
        let checkoutOptions = GTCheckoutOptions(strategy: .force) { path, completedSteps, totalSteps in
            progressBlock(GitCheckoutProgress(path: path, completedSteps: completedSteps, totalSteps: totalSteps))
        }
        if let localBranch = try? repository.lookUpBranch(withName: branchName, type: .local, success: nil) {
            try repository.checkoutReference(localBranch.reference, options: checkoutOptions)
            try repository.moveHEAD(to: localBranch.reference)
        } else {
            let remoteBranchName = "origin/\(branchName)"
            let remoteBranch = try repository.lookUpBranch(withName: remoteBranchName, type: .remote, success: nil)
            guard let remoteBranchOid = remoteBranch.oid else {
                throw AppError.repositoryRemoteBranchNotFound(branchName: remoteBranchName)
            }
            let localBranch = try repository.createBranchNamed(branchName, from: remoteBranchOid, message: nil)
            try localBranch.updateTrackingBranch(remoteBranch)
            try repository.checkoutReference(localBranch.reference, options: checkoutOptions)
            try repository.moveHEAD(to: localBranch.reference)
        }
    }

    func pull(options: GitCredentialOptions, transferProgressBlock: @escaping TransferProgressHandler) throws {
        let remote = try GTRemote(name: "origin", in: repository)
        try repository.pull(
            repository.currentBranch(),
            from: remote,
            withOptions: options.objectiveGitOptions,
            progress: Self.objectiveGitBlock(transferProgressBlock)
        )
    }

    func push(options: GitCredentialOptions, transferProgressBlock: @escaping PushProgressHandler) throws {
        let branch = try repository.currentBranch()
        let remote = try GTRemote(name: "origin", in: repository)
        try repository.push(branch, to: remote, withOptions: options.objectiveGitOptions) { current, total, bytes, stop in
            var shouldStop = stop.pointee.boolValue
            transferProgressBlock(GitPushProgress(current: current, total: total, bytes: bytes), &shouldStop)
            stop.pointee = ObjCBool(shouldStop)
        }
    }

    func getRecentCommits(count: Int) throws -> [GitCommit] {
        var commits = [GitCommit]()
        let enumerator = try GTEnumerator(repository: repository)
        if let targetOID = try repository.headReference().targetOID {
            try enumerator.pushSHA(targetOID.sha)
        }
        for _ in 0 ..< count {
            if let commit = try? enumerator.nextObject(withSuccess: nil) {
                commits.append(GitCommit(commit))
            }
        }
        return commits
    }

    func add(path: String) throws {
        try repository.index().addFile(path)
        try repository.index().write()
    }

    func rm(path: String) throws {
        guard let repoURL = repository.fileURL else {
            throw AppError.repositoryNotSet
        }

        let url = repoURL.appendingPathComponent(path)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        try repository.index().removeFile(path)
        try repository.index().write()
    }

    func mv(from: String, to: String) throws {
        guard let repoURL = repository.fileURL else {
            throw AppError.repositoryNotSet
        }

        let fromURL = repoURL.appendingPathComponent(from)
        let toURL = repoURL.appendingPathComponent(to)
        try FileManager.default.moveItem(at: fromURL, to: toURL)
        try add(path: to)
        try rm(path: from)
    }

    func commit(signature: GitSignature, message: String) throws -> GitCommit {
        guard let signature = GTSignature(signature) else {
            throw AppError.gitCreateSignature
        }
        let newTree = try repository.index().writeTree()
        if repository.isHEADUnborn {
            return try GitCommit(repository.createCommit(with: newTree, message: message, author: signature, committer: signature, parents: nil, updatingReferenceNamed: "HEAD"))
        }
        let headReference = try repository.headReference()
        let commitEnum = try GTEnumerator(repository: repository)
        try commitEnum.pushSHA(headReference.targetOID!.sha)
        guard let parent = commitEnum.nextObject() as? GTCommit else {
            throw AppError.gitCommit
        }
        return try GitCommit(repository.createCommit(with: newTree, message: message, author: signature, committer: signature, parents: [parent], updatingReferenceNamed: headReference.name))
    }

    func getLocalCommits() throws -> [GitCommit] {
        try localCommits().map(GitCommit.init)
    }

    func numberOfCommits() -> Int {
        Int(repository.numberOfCommits(inCurrentBranch: nil))
    }

    func reset() throws {
        let localCommits = try localCommits()
        if localCommits.isEmpty {
            return
        }
        guard let firstLocalCommit = localCommits.last,
              firstLocalCommit.parents.count == 1,
              let newHead = firstLocalCommit.parents.first else {
            throw AppError.gitReset
        }
        try repository.reset(to: newHead, resetType: .hard)
    }

    func lastCommitDate(path: String) throws -> Date {
        let blameHunks = try repository.blame(withFile: path, options: nil).hunks
        guard let latestCommitTime = blameHunks.map({ $0.finalSignature?.time?.timeIntervalSince1970 ?? 0 }).max() else {
            return Date(timeIntervalSince1970: 0)
        }
        return Date(timeIntervalSince1970: latestCommitTime)
    }

    private func localCommits() throws -> [GTCommit] {
        let remoteBranchName = "origin/\(branchName)"
        let remoteBranch = try repository.lookUpBranch(withName: remoteBranchName, type: .remote, success: nil)
        return try repository.localCommitsRelative(toRemoteBranch: remoteBranch)
    }

    private static func objectiveGitBlock(_ block: @escaping TransferProgressHandler) -> (UnsafePointer<git_transfer_progress>, UnsafeMutablePointer<ObjCBool>) -> Void {
        { progress, stop in
            var shouldStop = stop.pointee.boolValue
            block(GitTransferProgress(progress.pointee), &shouldStop)
            stop.pointee = ObjCBool(shouldStop)
        }
    }
}

extension GitCredentialOptions {
    /// The clone and remote option dictionaries ObjectiveGit expects; both keys share one provider.
    var objectiveGitOptions: [String: Any] {
        guard let credentialProvider else {
            return [:]
        }
        let provider = GTCredentialProvider { _, _, _ -> GTCredential? in
            credentialProvider.nextCredential().flatMap { try? GTCredential($0) }
        }
        return [
            GTRepositoryCloneOptionsCredentialProvider: provider,
            GTRepositoryRemoteOptionsCredentialProvider: provider,
        ]
    }
}

extension GTCredential {
    convenience init(_ spec: GitCredentialSpec) throws {
        switch spec {
        case let .userPassPlaintext(userName, password):
            try self.init(userName: userName, password: password)
        case let .sshKeyMemory(userName, publicKey, privateKey, passphrase):
            try self.init(userName: userName, publicKeyString: publicKey, privateKeyString: privateKey, passphrase: passphrase)
        }
    }
}

extension GTSignature {
    convenience init?(_ signature: GitSignature) {
        self.init(name: signature.name, email: signature.email, time: signature.time)
    }
}

public extension GitSignature {
    /// Whether the git backend accepts this name and email.
    var isValid: Bool {
        GTSignature(self) != nil
    }
}

extension GitSignature {
    init(_ signature: GTSignature, fallbackTime: Date) {
        self.init(name: signature.name ?? "", email: signature.email ?? "", time: signature.time ?? fallbackTime)
    }
}

extension GitCommit {
    init(_ commit: GTCommit) {
        self.init(
            sha: commit.sha,
            message: commit.message,
            date: commit.commitDate,
            author: commit.author.map { GitSignature($0, fallbackTime: commit.commitDate) }
        )
    }
}

extension GitTransferProgress {
    init(_ progress: git_transfer_progress) {
        self.init(
            receivedObjects: progress.received_objects,
            indexedObjects: progress.indexed_objects,
            totalObjects: progress.total_objects,
            receivedBytes: Int(progress.received_bytes)
        )
    }
}

public extension Error {
    /// Paths that conflicted when a pull tried to merge, if that is why it failed.
    var gitMergeConflictedFiles: [String]? {
        (self as NSError).userInfo[GTPullMergeConflictedFiles] as? [String]
    }
}
