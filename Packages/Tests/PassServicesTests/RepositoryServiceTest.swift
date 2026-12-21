//
//  RepositoryServiceTest.swift
//  PassServicesTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassCrypto
import PassGit
import PassStorage
import PassTestKeys
import PassTestSupport
import XCTest

@testable import PassServices

final class RepositoryServiceTest: XCTestCase {
    private static let remoteURL = Bundle.module.resourceURL!.appendingPathComponent("Fixtures/password-store-empty.git")

    private var storeURL: URL!
    private var settings: InMemorySettings!
    private var originalSettings: Settings!

    override func setUp() {
        super.setUp()
        originalSettings = Defaults
        settings = InMemorySettings()
        Defaults = settings
        storeURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: storeURL)
        Defaults = originalSettings
        super.tearDown()
    }

    func testWithoutWorkingCopy() {
        let repository = RepositoryService(storeURL: storeURL, settings: settings)

        XCTAssertFalse(repository.exists)
        XCTAssertNil(repository.gitRepository)
        XCTAssertNil(repository.numberOfCommits)
        XCTAssertThrowsError(try repository.localCommits()) { XCTAssertEqual($0 as? AppError, .repositoryNotSet) }
        XCTAssertThrowsError(try repository.reset()) { XCTAssertEqual($0 as? AppError, .repositoryNotSet) }
        XCTAssertThrowsError(try repository.commit(message: "message")) { XCTAssertEqual($0 as? AppError, .repositoryNotSet) }
    }

    func testCloneCommitAndReset() throws {
        let repository = RepositoryService(storeURL: storeURL, settings: settings)
        try repository.clone(from: Self.remoteURL, branchName: "main", options: GitCredentialOptions(), transferProgressBlock: { _, _ in }, checkoutProgressBlock: { _ in })
        XCTAssertTrue(repository.exists)
        let commitsAfterClone = try XCTUnwrap(repository.numberOfCommits)

        let fileURL = storeURL.appendingPathComponent("dir/file.gpg")
        try repository.createParentDirectories(of: fileURL)
        try Data("content".utf8).write(to: fileURL)
        try repository.add(path: "dir/file.gpg")
        try repository.commit(message: "Add file")

        XCTAssertEqual(repository.numberOfCommits, commitsAfterClone + 1)
        XCTAssertEqual(try repository.localCommits().count, 1)
        XCTAssertEqual(try repository.reset(), 1)
        XCTAssertEqual(try repository.localCommits().count, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testOpensExistingWorkingCopy() throws {
        try RepositoryService(storeURL: storeURL, settings: settings)
            .clone(from: Self.remoteURL, branchName: "main", options: GitCredentialOptions(), transferProgressBlock: { _, _ in }, checkoutProgressBlock: { _ in })

        let reopened = RepositoryService(storeURL: storeURL, settings: settings)

        XCTAssertNotNil(reopened.gitRepository)
        XCTAssertNotNil(reopened.numberOfCommits)
    }

    func testFailedCloneClosesPreviousRepository() throws {
        let repository = RepositoryService(storeURL: storeURL, settings: settings)
        try repository.clone(from: Self.remoteURL, branchName: "main", options: GitCredentialOptions(), transferProgressBlock: { _, _ in }, checkoutProgressBlock: { _ in })
        let missingRemoteURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)

        XCTAssertThrowsError(
            try repository.clone(from: missingRemoteURL, branchName: "main", options: GitCredentialOptions(), transferProgressBlock: { _, _ in }, checkoutProgressBlock: { _ in })
        )

        XCTAssertFalse(repository.exists)
        XCTAssertNil(repository.gitRepository)
        XCTAssertNil(repository.numberOfCommits)
    }

    func testRemoveWorkingCopy() throws {
        let repository = RepositoryService(storeURL: storeURL, settings: settings)
        try repository.clone(from: Self.remoteURL, branchName: "main", options: GitCredentialOptions(), transferProgressBlock: { _, _ in }, checkoutProgressBlock: { _ in })

        repository.removeWorkingCopy()

        XCTAssertFalse(repository.exists)
        XCTAssertNil(repository.gitRepository)
    }

    func testRemoveEmptyParentDirectoriesStopsAtNonEmptyDirectory() throws {
        let repository = RepositoryService(storeURL: storeURL, settings: settings)
        let fileURL = storeURL.appendingPathComponent("a/b/c/file.gpg")
        try repository.createParentDirectories(of: fileURL)
        try Data().write(to: storeURL.appendingPathComponent("a/keep.gpg"))

        try repository.removeEmptyParentDirectories(of: fileURL)

        XCTAssertFalse(FileManager.default.fileExists(atPath: storeURL.appendingPathComponent("a/b").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: storeURL.appendingPathComponent("a/keep.gpg").path))
    }
}
