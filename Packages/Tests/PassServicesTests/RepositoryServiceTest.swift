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

    override func setUp() {
        super.setUp()
        settings = InMemorySettings()
        storeURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: storeURL)
        super.tearDown()
    }

    func testWithoutWorkingCopy() async {
        let repository = RepositoryService(storeURL: storeURL, settings: settings)

        XCTAssertFalse(repository.exists)
        XCTAssertFalse(repository.isOpen)
        let numberOfCommits = await repository.numberOfCommits
        XCTAssertNil(numberOfCommits)
        await assertThrowsError {
            try await repository.localCommits()
        } check: {
            XCTAssertEqual($0 as? AppError, .repositoryNotSet)
        }
        await assertThrowsError {
            try await repository.reset()
        } check: {
            XCTAssertEqual($0 as? AppError, .repositoryNotSet)
        }
        await assertThrowsError {
            try await repository.save(Data(), at: "a.gpg", message: "message")
        } check: {
            XCTAssertEqual($0 as? AppError, .repositoryNotSet)
        }
        XCTAssertFalse(repository.exists)
    }

    func testCloneCommitAndReset() async throws {
        let repository = RepositoryService(storeURL: storeURL, settings: settings)
        try await clone(into: repository)
        XCTAssertTrue(repository.exists)
        let commitsAfterClone = try await numberOfCommits(of: repository)

        try await repository.save(Data("content".utf8), at: "dir/file.gpg", message: "Add file")

        let fileURL = storeURL.appendingPathComponent("dir/file.gpg")
        XCTAssertEqual(try Data(contentsOf: fileURL), Data("content".utf8))
        let commitsAfterSave = try await numberOfCommits(of: repository)
        XCTAssertEqual(commitsAfterSave, commitsAfterClone + 1)
        let localCommits = try await repository.localCommits()
        XCTAssertEqual(localCommits.map(\.message), ["Add file"])
        let discardedCommits = try await repository.reset()
        XCTAssertEqual(discardedCommits, 1)
        let localCommitsAfterReset = try await repository.localCommits()
        XCTAssertEqual(localCommitsAfterReset, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testOpensExistingWorkingCopy() async throws {
        try await clone(into: RepositoryService(storeURL: storeURL, settings: settings))

        let reopened = RepositoryService(storeURL: storeURL, settings: settings)

        XCTAssertTrue(reopened.isOpen)
        let numberOfCommits = await reopened.numberOfCommits
        XCTAssertNotNil(numberOfCommits)
    }

    func testFailedCloneClosesPreviousRepository() async throws {
        let repository = RepositoryService(storeURL: storeURL, settings: settings)
        try await clone(into: repository)
        let missingRemoteURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)

        await assertThrowsError {
            try await clone(into: repository, from: missingRemoteURL)
        } check: { _ in }

        XCTAssertFalse(repository.exists)
        XCTAssertFalse(repository.isOpen)
        let numberOfCommits = await repository.numberOfCommits
        XCTAssertNil(numberOfCommits)
    }

    func testRemoveWorkingCopy() async throws {
        let repository = RepositoryService(storeURL: storeURL, settings: settings)
        try await clone(into: repository)

        repository.removeWorkingCopy()

        XCTAssertFalse(repository.exists)
        XCTAssertFalse(repository.isOpen)
    }

    func testRemoveWorkingCopyClosesTheRepositoryBeforeDeletingItsFiles() async throws {
        nonisolated(unsafe) let fileManager = ObservedFileManager()
        let repository = RepositoryService(storeURL: storeURL, settings: settings, fileManager: fileManager)
        try await clone(into: repository)
        var isOpenWhileDeleting = [Bool]()
        fileManager.willRemoveItem = { _ in isOpenWhileDeleting.append(repository.isOpen) }

        repository.removeWorkingCopy()

        XCTAssertEqual(isOpenWhileDeleting, [false])
        XCTAssertFalse(repository.exists)
    }

    func testCloneDropsItsResultWhenTheWorkingCopyIsRemovedMeanwhile() async {
        let repository = RepositoryService(storeURL: storeURL, settings: settings)

        await assertThrowsError {
            try await repository.clone(
                from: Self.remoteURL,
                branchName: "main",
                options: GitCredentialOptions(),
                transferProgressBlock: { _, _ in repository.removeWorkingCopy() },
                checkoutProgressBlock: { _ in }
            )
        } check: {
            XCTAssertEqual($0 as? AppError, .repositoryNotSet)
        }

        XCTAssertFalse(repository.exists)
        XCTAssertFalse(repository.isOpen)
    }

    func testPullDropsItsResultWhenTheWorkingCopyIsRemovedMeanwhile() async throws {
        let remoteURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).git")
        try FileManager.default.copyItem(at: Self.remoteURL, to: remoteURL)
        // empty in the fixture, so not kept by git
        try FileManager.default.createDirectory(at: remoteURL.appendingPathComponent("objects/pack"), withIntermediateDirectories: true)
        let otherStoreURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: remoteURL)
            try? FileManager.default.removeItem(at: otherStoreURL)
        }
        let repository = RepositoryService(storeURL: storeURL, settings: settings)
        try await clone(into: repository, from: remoteURL)
        let otherRepository = RepositoryService(storeURL: otherStoreURL, settings: settings)
        try await clone(into: otherRepository, from: remoteURL)
        try await otherRepository.save(Data("content".utf8), at: "a.gpg", message: "Add")
        try await otherRepository.push(options: GitCredentialOptions(), transferProgressBlock: { _, _ in })

        await assertThrowsError {
            try await repository.pull(options: GitCredentialOptions(), progressBlock: { _, _ in repository.removeWorkingCopy() })
        } check: {
            XCTAssertEqual($0 as? AppError, .repositoryNotSet)
        }

        XCTAssertFalse(repository.exists)
        XCTAssertFalse(repository.isOpen)
    }

    func testDeleteAndMoveRemoveOnlyEmptyParentDirectories() async throws {
        let repository = RepositoryService(storeURL: storeURL, settings: settings)
        try await clone(into: repository)
        for path in ["a/b/c/deleted.gpg", "a/d/moved.gpg", "a/keep.gpg"] {
            try await repository.save(Data(path.utf8), at: path, message: "Add")
        }

        try await repository.delete(path: "a/b/c/deleted.gpg", isDirectory: false, message: "Delete")
        try await repository.move(from: "a/d/moved.gpg", to: "e/f/moved.gpg", message: "Move")

        XCTAssertFalse(FileManager.default.fileExists(atPath: storeURL.appendingPathComponent("a/b").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: storeURL.appendingPathComponent("a/d").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: storeURL.appendingPathComponent("a/keep.gpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: storeURL.appendingPathComponent("e/f/moved.gpg").path))
        let localCommits = try await repository.localCommits()
        XCTAssertEqual(localCommits.count, 5)
    }

    func testWorkingCopyIsUntouchedWithoutValidSignature() async throws {
        let repository = RepositoryService(storeURL: storeURL, settings: settings)
        try await clone(into: repository)
        try await repository.save(Data("old".utf8), at: "a.gpg", message: "Add")
        settings.gitSignatureName = "<>"
        XCTAssertNil(repository.signatureForNow)

        for change in [
            { try await repository.save(Data("new".utf8), at: "a.gpg", message: "Edit") },
            { try await repository.move(from: "a.gpg", to: "b.gpg", message: "Move") },
            { try await repository.delete(path: "a.gpg", isDirectory: false, message: "Delete") },
        ] {
            await assertThrowsError(change, check: { XCTAssertEqual($0 as? AppError, .repositoryNotSet) })
        }

        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathComponent("a.gpg")), Data("old".utf8))
    }

    func testSaveReplacesOnlyTheExpectedFile() async throws {
        let repository = RepositoryService(storeURL: storeURL, settings: settings)
        try await clone(into: repository)
        try await repository.save(Data("old".utf8), at: "a.gpg", message: "Add")
        let fileURL = storeURL.appendingPathComponent("a.gpg")

        try await repository.save(Data("new".utf8), at: "a.gpg", message: "Edit", replacing: Data("old".utf8))
        XCTAssertEqual(try Data(contentsOf: fileURL), Data("new".utf8))

        await assertThrowsError {
            try await repository.save(Data("newer".utf8), at: "a.gpg", message: "Edit", replacing: Data("old".utf8))
        } check: {
            XCTAssertTrue($0 is FileChangedError)
        }
        XCTAssertEqual(try Data(contentsOf: fileURL), Data("new".utf8))

        try await repository.delete(path: "a.gpg", isDirectory: false, message: "Delete")
        await assertThrowsError {
            try await repository.save(Data("newer".utf8), at: "a.gpg", message: "Edit", replacing: Data("new".utf8))
        } check: {
            XCTAssertTrue($0 is FileChangedError)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
        let localCommits = try await repository.localCommits()
        XCTAssertEqual(localCommits.count, 3)
    }

    func testConcurrentChangesAreCommittedSeparately() async throws {
        let repository = RepositoryService(storeURL: storeURL, settings: settings)
        try await clone(into: repository)

        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0 ..< 20 {
                group.addTask { try await repository.save(Data("\(index)".utf8), at: "\(index).gpg", message: "\(index)") }
            }
            try await group.waitForAll()
        }

        let localCommits = try await repository.localCommits()
        XCTAssertEqual(Set(localCommits.map(\.message)), Set((0 ..< 20).map { "\($0)" }))
    }

    @MainActor
    func testGitOperationsRunOffTheMainThread() async {
        let repository = RepositoryService(storeURL: storeURL, settings: settings)

        let isMainThread = await Self.isMainThread(on: repository)

        XCTAssertFalse(isMainThread)
    }

    private static func isMainThread(on _: isolated RepositoryService) -> Bool {
        Thread.isMainThread
    }

    private func clone(into repository: RepositoryService, from remoteURL: URL = remoteURL) async throws {
        try await repository.clone(from: remoteURL, branchName: "main", options: GitCredentialOptions(), transferProgressBlock: { _, _ in }, checkoutProgressBlock: { _ in })
    }

    private func numberOfCommits(of repository: RepositoryService) async throws -> Int {
        let numberOfCommits = await repository.numberOfCommits
        return try XCTUnwrap(numberOfCommits)
    }
}

private final class ObservedFileManager: FileManager {
    var willRemoveItem: ((URL) -> Void)?

    override func removeItem(at url: URL) throws {
        willRemoveItem?(url)
        try super.removeItem(at: url)
    }
}
