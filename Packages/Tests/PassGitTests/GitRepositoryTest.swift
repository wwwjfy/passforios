//
//  GitRepositoryTest.swift
//  PassGitTests
//
//  Created by Mingshen Sun on 1/26/25.
//  Copyright © 2025 Bob Sun. All rights reserved.
//

import Libgit2
import PassCore
import XCTest
@testable import PassGit

final class GitRepositoryTest: XCTestCase {
    private var bareRepositoryURL: URL!
    private var workingRepositoryURL: URL!
    private var repository: Libgit2Repository!
    private let fileManager = FileManager.default
    private let checkoutProgressBlock: CheckoutProgressHandler = { _ in
    }

    private let transferProgressBlock: TransferProgressHandler = { _, _ in
    }

    private let pushProgressBlock: PushProgressHandler = { _, _ in
    }

    override func setUpWithError() throws {
        try super.setUpWithError()
        bareRepositoryURL = fileManager.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        workingRepositoryURL = fileManager.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try? fileManager.createDirectory(
            at: bareRepositoryURL,
            withIntermediateDirectories: true
        )

        initializeLibgit2()
        var bareRepository: OpaquePointer?
        try gitTry(git_repository_init(&bareRepository, bareRepositoryURL.path, 1))
        git_repository_free(bareRepository)

        repository = try clone(to: workingRepositoryURL)
    }

    func testSetup() {
        let dotGitFileURL = workingRepositoryURL.appendingPathComponent(".git")
        XCTAssertTrue(fileManager.fileExists(atPath: dotGitFileURL.path))
    }

    func testCommitHeadUnborn() throws {
        _ = try repository.commit(name: "name", email: "email@email.com", message: "message")
    }

    func testCommit() throws {
        try ["file1", "file2"].forEach { filename in
            let fileURL = workingRepositoryURL.appendingPathComponent(filename)
            try "change1".write(toFile: fileURL.path, atomically: true, encoding: .utf8)
            try repository.add(path: filename)
            _ = try repository.commit(name: "name", email: "email@email.com", message: "message: \(filename)")
        }
    }

    func testPush() throws {
        try testCommit()
        try repository.push(options: GitCredentialOptions(), transferProgressBlock: pushProgressBlock)
    }

    func testGetRecentCommits() throws {
        _ = try repository.commit(name: "name", email: "email@email.com", message: "message1")
        let commit = try repository.getRecentCommits(count: 1)
        XCTAssertEqual(commit.first?.message, "message1")
    }

    func testGetLocalCommits() throws {
        try ["file1", "file2"].forEach { filename in
            let fileURL = workingRepositoryURL.appendingPathComponent(filename)
            try "change".write(toFile: fileURL.path, atomically: true, encoding: .utf8)
            try repository.add(path: filename)
            _ = try repository.commit(name: "name", email: "email@email.com", message: "message: \(filename)")
        }
        try repository.push(options: GitCredentialOptions(), transferProgressBlock: pushProgressBlock)
        try ["file3", "file4"].forEach { filename in
            let fileURL = workingRepositoryURL.appendingPathComponent(filename)
            try "change".write(toFile: fileURL.path, atomically: true, encoding: .utf8)
            try repository.add(path: filename)
            _ = try repository.commit(name: "name", email: "email@email.com", message: "message: \(filename)")
        }
        let commit = try repository.getLocalCommits()
        XCTAssertEqual(commit.first?.message, "message: file4")
    }

    func testRm() throws {
        try ["file1", "file2"].forEach { filename in
            let fileURL = workingRepositoryURL.appendingPathComponent(filename)
            try "change1".write(toFile: fileURL.path, atomically: true, encoding: .utf8)
            try repository.add(path: filename)
            _ = try repository.commit(name: "name", email: "email@email.com", message: "message: add \(filename)")
        }

        try repository.rm(path: "file1")
        let commit = try repository.commit(name: "name", email: "email@email.com", message: "message: remove file1")
        XCTAssertEqual(commit.message, "message: remove file1")
        XCTAssertFalse(fileManager.fileExists(atPath: workingRepositoryURL.appendingPathComponent("file1").path))
    }

    func testMv() throws {
        try ["file1", "file2"].forEach { filename in
            let fileURL = workingRepositoryURL.appendingPathComponent(filename)
            try "change1".write(toFile: fileURL.path, atomically: true, encoding: .utf8)
            try repository.add(path: filename)
            _ = try repository.commit(name: "name", email: "email@email.com", message: "message: add \(filename)")
        }

        try repository.mv(from: "file1", to: "file3")
        let commit = try repository.commit(name: "name", email: "email@email.com", message: "message: remove file1")
        XCTAssertEqual(commit.message, "message: remove file1")
        XCTAssertFalse(fileManager.fileExists(atPath: workingRepositoryURL.appendingPathComponent("file1").path))
        XCTAssertTrue(fileManager.fileExists(atPath: workingRepositoryURL.appendingPathComponent("file3").path))
    }

    func testCommitsAreMappedToSwiftValues() throws {
        let before = Date(timeIntervalSinceNow: -2)
        let created = try repository.commit(name: "name", email: "email@email.com", message: "message1")
        let commit = try XCTUnwrap(repository.getRecentCommits(count: 1).first)

        XCTAssertEqual(commit, created)
        XCTAssertEqual(commit.sha.count, 40)
        XCTAssertEqual(commit.message, "message1")
        XCTAssertEqual(commit.author?.name, "name")
        XCTAssertEqual(commit.author?.email, "email@email.com")
        XCTAssertGreaterThanOrEqual(commit.date, before)
        XCTAssertLessThanOrEqual(commit.date, Date(timeIntervalSinceNow: 2))
    }

    func testCommitWithInvalidSignatureThrows() {
        XCTAssertThrowsError(try repository.commit(name: "<name>", email: "email@email.com", message: "message")) {
            XCTAssertEqual($0 as? AppError, .gitCreateSignature)
        }
    }

    func testSignatureValidity() {
        XCTAssertTrue(GitSignature(name: "name", email: "email@email.com").isValid)
        XCTAssertFalse(GitSignature(name: "na<me", email: "email@email.com").isValid)
        XCTAssertFalse(GitSignature(name: "name", email: "email>").isValid)
        XCTAssertFalse(GitSignature(name: " ", email: "email@email.com").isValid)
    }

    func testTransferProgressIsMapped() {
        var progress = git_indexer_progress()
        progress.total_objects = 10
        progress.indexed_objects = 3
        progress.received_objects = 5
        progress.received_bytes = 1234

        XCTAssertEqual(
            GitTransferProgress(progress),
            GitTransferProgress(receivedObjects: 5, indexedObjects: 3, totalObjects: 10, receivedBytes: 1234)
        )
    }

    func testNumberOfCommits() throws {
        XCTAssertEqual(repository.numberOfCommits(), 0)
        try commit(["file1": "1"])
        try commit(["file2": "2"])
        XCTAssertEqual(repository.numberOfCommits(), 2)
    }

    func testCheckoutBranchThatIsOnlyOnTheRemote() throws {
        try commitAndPush(["file": "master"])
        let other = try cloneOther()
        try pushNewBranch("feature", files: ["file": "feature", "new": "feature"])

        try other.pull(transferProgressBlock)
        try other.checkoutAndChangeBranch(branchName: "feature", progressBlock: checkoutProgressBlock)

        XCTAssertEqual(try contents(of: "file", in: otherRepositoryURL), "feature")
        XCTAssertEqual(try contents(of: "new", in: otherRepositoryURL), "feature")
        XCTAssertEqual(try other.getLocalCommits(), [])
        try other.checkoutAndChangeBranch(branchName: "master", progressBlock: checkoutProgressBlock)
        XCTAssertEqual(try contents(of: "file", in: otherRepositoryURL), "master")
        XCTAssertFalse(fileManager.fileExists(atPath: otherRepositoryURL.appendingPathComponent("new").path))
    }

    func testCloneOfAnotherBranch() throws {
        try commitAndPush(["file": "master"])
        try pushNewBranch("feature", files: ["file": "feature"])

        let other = try clone(to: otherRepositoryURL, branchName: "feature")

        XCTAssertEqual(try contents(of: "file", in: otherRepositoryURL), "feature")
        XCTAssertEqual(try other.getLocalCommits(), [])
    }

    func testCheckoutUnknownBranch() throws {
        try commitAndPush(["file": "1"])
        XCTAssertThrowsError(try repository.checkoutAndChangeBranch(branchName: "nowhere", progressBlock: checkoutProgressBlock)) {
            XCTAssertEqual($0 as? AppError, .repositoryRemoteBranchNotFound(branchName: "origin/nowhere"))
        }
    }

    func testPullFastForward() throws {
        try commitAndPush(["changed": "1", "deleted": "1"])
        let other = try cloneOther()
        try other.rm(path: "deleted")
        try commit(["changed": "2", "added": "2"], to: other, at: otherRepositoryURL)
        try other.push(pushProgressBlock)

        try repository.pull(transferProgressBlock)

        XCTAssertEqual(try repository.getRecentCommits(count: 5), try other.getRecentCommits(count: 5))
        XCTAssertEqual(try contents(of: "changed"), "2")
        XCTAssertEqual(try contents(of: "added"), "2")
        XCTAssertFalse(fileManager.fileExists(atPath: workingRepositoryURL.appendingPathComponent("deleted").path))
        XCTAssertEqual(try repository.getLocalCommits(), [])
        try repository.pull(transferProgressBlock)
        XCTAssertEqual(repository.numberOfCommits(), 2)
    }

    func testPullMergesDivergedBranches() throws {
        try commitAndPush(["file": "1", "theirs": "1", "ours": "1"])
        let other = try cloneOther()
        try commit(["theirs": "2"], to: other, at: otherRepositoryURL)
        try other.push(pushProgressBlock)
        try commit(["ours": "2"])

        try repository.pull(transferProgressBlock)

        XCTAssertEqual(try contents(of: "theirs"), "2")
        XCTAssertEqual(try contents(of: "ours"), "2")
        let merge = try XCTUnwrap(repository.getRecentCommits(count: 1).first)
        XCTAssertEqual(merge.message, "Merge branch 'master'")
        XCTAssertEqual(merge.author?.name, "puller")
        XCTAssertEqual(try repository.getLocalCommits().count, 2)
        try repository.push(pushProgressBlock)
        XCTAssertEqual(try repository.getLocalCommits(), [])
        try other.pull(transferProgressBlock)
        XCTAssertEqual(try contents(of: "ours", in: otherRepositoryURL), "2")
    }

    func testPullWithConflictChangesNothing() throws {
        try commitAndPush(["file": "1", "other": "1"])
        let other = try cloneOther()
        try commit(["file": "theirs", "other": "theirs"], to: other, at: otherRepositoryURL)
        try other.push(pushProgressBlock)
        try commit(["file": "ours"])

        XCTAssertThrowsError(try repository.pull(transferProgressBlock)) {
            XCTAssertEqual(($0 as? GitMergeConflictError)?.paths, ["file"])
        }

        XCTAssertEqual(try contents(of: "file"), "ours")
        XCTAssertEqual(try contents(of: "other"), "1")
        try commit(["new": "1"])
        XCTAssertEqual(try repository.getLocalCommits().count, 2)
    }

    func testPullWithFailingBranchUpdateKeepsTheWorkingTree() throws {
        try commitAndPush(["changed": "1", "deleted": "1"])
        let other = try cloneOther()
        try other.rm(path: "deleted")
        try commit(["changed": "2", "added": "2"], to: other, at: otherRepositoryURL)
        try other.push(pushProgressBlock)
        let lockURL = workingRepositoryURL.appendingPathComponent(".git/refs/heads/master.lock")
        try Data().write(to: lockURL)

        XCTAssertThrowsError(try repository.pull(transferProgressBlock))

        XCTAssertEqual(try contents(of: "changed"), "1")
        XCTAssertEqual(try contents(of: "deleted"), "1")
        XCTAssertFalse(fileManager.fileExists(atPath: workingRepositoryURL.appendingPathComponent("added").path))
        XCTAssertEqual(try numberOfChangedFiles(), 0)
        try fileManager.removeItem(at: lockURL)
        try repository.pull(transferProgressBlock)
        XCTAssertEqual(try contents(of: "changed"), "2")
    }

    func testPullWithFailingCheckoutKeepsTheWorkingTree() throws {
        try commitAndPush(["changed": "1", "dir/kept": "1"])
        let other = try cloneOther()
        try commit(["changed": "2", "dir/added": "2"], to: other, at: otherRepositoryURL)
        try other.push(pushProgressBlock)
        let directoryURL = workingRepositoryURL.appendingPathComponent("dir")
        try fileManager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directoryURL.path)
        defer { try? fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directoryURL.path) }

        XCTAssertThrowsError(try repository.pull(transferProgressBlock))

        XCTAssertEqual(try contents(of: "changed"), "1")
        XCTAssertFalse(fileManager.fileExists(atPath: directoryURL.appendingPathComponent("added").path))
        XCTAssertEqual(try numberOfChangedFiles(), 0)
        try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directoryURL.path)
        try repository.pull(transferProgressBlock)
        XCTAssertEqual(try contents(of: "dir/added"), "2")
    }

    func testPushOfDivergedBranchFails() throws {
        try commitAndPush(["file": "1"])
        let other = try cloneOther()
        try commit(["file": "2"], to: other, at: otherRepositoryURL)
        try other.push(pushProgressBlock)
        try commit(["file": "3"])

        XCTAssertThrowsError(try repository.push(pushProgressBlock))
        XCTAssertEqual(try repository.getLocalCommits().count, 1)
    }

    func testReset() throws {
        try commitAndPush(["file": "1"])
        try commit(["file": "2"])
        try commit(["new": "2"])

        try repository.reset()

        XCTAssertEqual(try repository.getLocalCommits(), [])
        XCTAssertEqual(try contents(of: "file"), "1")
        XCTAssertFalse(fileManager.fileExists(atPath: workingRepositoryURL.appendingPathComponent("new").path))
        try repository.reset()
        XCTAssertEqual(repository.numberOfCommits(), 1)
    }

    func testLastCommitDate() throws {
        let dates = [1000, 2000, 3000].map { Date(timeIntervalSince1970: $0) }
        try commit(["dir/a": "1", "b": "1"], date: dates[0])
        try commit(["dir/a": "2"], date: dates[1])
        try commit(["c": "1"], date: dates[2])

        XCTAssertEqual(try repository.lastCommitDate(path: "dir/a"), dates[1])
        XCTAssertEqual(try repository.lastCommitDate(path: "b"), dates[0])
        XCTAssertEqual(try repository.lastCommitDate(path: "c"), dates[2])
        XCTAssertThrowsError(try repository.lastCommitDate(path: "missing"))
    }

    func testWrongSSHKeyPassphraseIsRecognized() {
        let prefix = "failed to authenticate SSH session: "
        for message in ["Wrong passphrase for private key", "Unable to extract public key from private key file: Unsupported private key file format"] {
            XCTAssertTrue(Libgit2Error(code: -1, category: Int32(GIT_ERROR_SSH.rawValue), message: prefix + message).isWrongSSHKeyPassphrase)
        }
        XCTAssertFalse(Libgit2Error(code: -1, category: Int32(GIT_ERROR_SSH.rawValue), message: prefix + "Unable to send userauth-publickey request").isWrongSSHKeyPassphrase)
        XCTAssertFalse(Libgit2Error(code: -1, category: Int32(GIT_ERROR_NET.rawValue), message: "failed to connect").isWrongSSHKeyPassphrase)
        XCTAssertFalse(AppError.gitCommit.isWrongSSHKeyPassphrase)
    }

    func testErrorWithoutLibgit2ErrorFallsBackToCode() {
        git_error_clear()
        let error = Libgit2Error.last(code: -1)
        XCTAssertEqual(error.message, "Git error -1")
        XCTAssertEqual(error.category, 0)
    }

    private var otherRepositoryURL: URL {
        bareRepositoryURL.appendingPathExtension("other")
    }

    private func clone(to url: URL, branchName: String = "master") throws -> Libgit2Repository {
        try Libgit2Repository(
            from: bareRepositoryURL,
            to: url,
            branchName: branchName,
            options: GitCredentialOptions(),
            transferProgressBlock: transferProgressBlock,
            checkoutProgressBlock: checkoutProgressBlock
        )
    }

    private func cloneOther() throws -> Libgit2Repository {
        try clone(to: otherRepositoryURL)
    }

    private func contents(of path: String, in url: URL? = nil) throws -> String {
        try String(contentsOf: (url ?? workingRepositoryURL).appendingPathComponent(path), encoding: .utf8)
    }

    private func commit(_ files: [String: String], to other: Libgit2Repository? = nil, at url: URL? = nil, date: Date = Date()) throws {
        let repository: Libgit2Repository = other ?? repository
        for (path, content) in files {
            let fileURL = (url ?? workingRepositoryURL).appendingPathComponent(path)
            try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
            try repository.add(path: path)
        }
        _ = try repository.commit(signature: GitSignature(name: "name", email: "email@email.com", time: date), message: "message")
    }

    /// Counts the differences between HEAD, the index and the working tree.
    private func numberOfChangedFiles() throws -> Int {
        var repository: OpaquePointer?
        try gitTry(git_repository_open(&repository, workingRepositoryURL.path))
        defer { git_repository_free(repository) }
        var status: OpaquePointer?
        try gitTry(git_status_list_new(&status, repository, nil))
        defer { git_status_list_free(status) }
        return git_status_list_entrycount(status)
    }

    private func commitAndPush(_ files: [String: String]) throws {
        try commit(files)
        try repository.push(pushProgressBlock)
    }

    /// Commits `files` to a new branch of the remote, from a clone of its own.
    private func pushNewBranch(_ name: String, files: [String: String]) throws {
        let url = bareRepositoryURL.appendingPathExtension("branch")
        defer { try? fileManager.removeItem(at: url) }
        _ = try clone(to: url)
        try "ref: refs/heads/\(name)".write(to: url.appendingPathComponent(".git/HEAD"), atomically: true, encoding: .utf8)
        let branch = try Libgit2Repository(with: url)
        try commit(files, to: branch, at: url)
        try branch.push(pushProgressBlock)
    }

    override func tearDownWithError() throws {
        repository = nil
        try? fileManager.removeItem(at: otherRepositoryURL)
        try fileManager.removeItem(at: bareRepositoryURL)
        try fileManager.removeItem(at: workingRepositoryURL)
        super.tearDown()
    }
}

private extension Libgit2Repository {
    func pull(_ progressBlock: @escaping TransferProgressHandler) throws {
        try pull(options: GitCredentialOptions(), signature: GitSignature(name: "puller", email: "email@email.com"), transferProgressBlock: progressBlock)
    }

    func push(_ progressBlock: @escaping PushProgressHandler) throws {
        try push(options: GitCredentialOptions(), transferProgressBlock: progressBlock)
    }
}
