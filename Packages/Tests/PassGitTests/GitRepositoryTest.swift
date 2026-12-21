//
//  GitRepositoryTest.swift
//  PassGitTests
//
//  Created by Mingshen Sun on 1/26/25.
//  Copyright © 2025 Bob Sun. All rights reserved.
//

import ObjectiveGit
import os
import PassCore
import XCTest
@testable import PassGit

final class GitRepositoryTest: XCTestCase {
    private var bareRepositoryURL: URL!
    private var workingRepositoryURL: URL!
    private var repository: ObjectiveGitRepository!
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

        let options = [
            GTRepositoryInitOptionsFlags: GTRepositoryInitFlags.bare.rawValue,
        ]
        try GTRepository.initializeEmpty(atFileURL: bareRepositoryURL, options: options)

        repository = try ObjectiveGitRepository(from: bareRepositoryURL, to: workingRepositoryURL, branchName: "master", options: GitCredentialOptions(), transferProgressBlock: transferProgressBlock, checkoutProgressBlock: checkoutProgressBlock)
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

    func testCheckoutAndChangeBranch() throws {
        _ = try repository.commit(name: "name", email: "email@email.com", message: "message")
        let repo = repository.repository
        let branchName = "feature-branch"
        let head = try repo.headReference()
        let branch = try repo.createBranchNamed(branchName, from: head.targetOID!, message: nil)
        let remote = try GTRemote(name: "origin", in: repo)
        try repo.pushBranches([branch], to: remote)

        try repository.checkoutAndChangeBranch(branchName: "feature-branch", progressBlock: checkoutProgressBlock)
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
        var progress = git_transfer_progress()
        progress.total_objects = 10
        progress.indexed_objects = 3
        progress.received_objects = 5
        progress.received_bytes = 1234

        XCTAssertEqual(
            GitTransferProgress(progress),
            GitTransferProgress(receivedObjects: 5, indexedObjects: 3, totalObjects: 10, receivedBytes: 1234)
        )
    }

    func testCredentialOptionsWithoutProviderAreEmpty() {
        XCTAssertTrue(GitCredentialOptions().objectiveGitOptions.isEmpty)
    }

    func testCredentialOptionsShareOneProvider() throws {
        let specs = OSAllocatedUnfairLock<[GitCredentialSpec?]>(initialState: [.userPassPlaintext(userName: "user", password: "password"), nil])
        let options = GitCredentialOptions(credentialProvider: GitCredentialProvider { specs.withLock { $0.removeFirst() } }).objectiveGitOptions

        XCTAssertEqual(options.count, 2)
        let cloneProvider = try XCTUnwrap(options[GTRepositoryCloneOptionsCredentialProvider] as? GTCredentialProvider)
        let remoteProvider = try XCTUnwrap(options[GTRepositoryRemoteOptionsCredentialProvider] as? GTCredentialProvider)
        XCTAssertEqual(cloneProvider, remoteProvider)
        XCTAssertNotNil(cloneProvider.credential(for: .userPassPlaintext, url: nil, userName: nil))
        XCTAssertNil(cloneProvider.credential(for: .userPassPlaintext, url: nil, userName: nil))
    }

    func testMergeConflictedFiles() {
        let conflict = NSError(domain: GTGitErrorDomain, code: -1, userInfo: [GTPullMergeConflictedFiles: ["a.gpg", "b.gpg"]])
        XCTAssertEqual(conflict.gitMergeConflictedFiles, ["a.gpg", "b.gpg"])
        XCTAssertNil(NSError(domain: GTGitErrorDomain, code: -1).gitMergeConflictedFiles)
        XCTAssertNil(AppError.gitCommit.gitMergeConflictedFiles)
    }

    override func tearDownWithError() throws {
        try fileManager.removeItem(at: bareRepositoryURL)
        try fileManager.removeItem(at: workingRepositoryURL)
        super.tearDown()
    }
}
