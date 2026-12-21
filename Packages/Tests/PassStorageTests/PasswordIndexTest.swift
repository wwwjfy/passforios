//
//  PasswordIndexTest.swift
//  PassStorageTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import CoreData
import PassCore
import XCTest

@testable import PassStorage

final class PasswordIndexTest: CoreDataTestCase {
    private var index: PasswordIndex!

    override func setUpWithError() throws {
        try super.setUpWithError()
        index = PasswordIndex(persistence: controller)
    }

    override func tearDown() {
        index = nil
        super.tearDown()
    }

    @MainActor
    func testInsertCreatesMissingDirectories() async throws {
        let entity = try await insert(Password(name: "github.com", path: "work/dev/github.com.gpg", plainText: ""))

        XCTAssertEqual(entity.name, "github.com")
        XCTAssertFalse(entity.isDir)
        XCTAssertEqual(entity.parent?.path, "work/dev")
        XCTAssertEqual(entity.parent?.parent?.path, "work")
        XCTAssertNil(entity.parent?.parent?.parent)
        XCTAssertEqual(index.numberOfPasswords, 1)
        XCTAssertEqual(index.children(of: nil).map(\.path), ["work"])
        XCTAssertTrue(index.entity(path: "work/dev")!.isDir)
    }

    @MainActor
    func testInsertReusesDirectoryAndMarksItUnsynced() async throws {
        _ = try await index.insert(Password(name: "a", path: "work/a.gpg", plainText: ""))
        _ = PasswordEntity.updateAllToSynced(in: controller.viewContext())
        controller.viewContext().refreshAllObjects()
        XCTAssertTrue(index.unsyncedEntities().isEmpty)

        let entity = try await insert(Password(name: "b", path: "work/b.gpg", plainText: ""))

        let directory = try XCTUnwrap(index.entity(path: "work"))
        XCTAssertEqual(entity.parent, directory)
        XCTAssertFalse(directory.isSynced)
        XCTAssertEqual(Set(index.unsyncedEntities().map(\.path)), ["work", "work/b.gpg"])
    }

    @MainActor
    func testInsertDuplicateThrows() async throws {
        let password = Password(name: "a", path: "a.gpg", plainText: "")
        _ = try await index.insert(password)

        do {
            _ = try await index.insert(password)
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? AppError, .passwordDuplicated)
        }
    }

    @MainActor
    func testDeleteRemovesEmptyAncestors() async throws {
        _ = try await index.insert(Password(name: "a", path: "work/dev/a.gpg", plainText: ""))
        _ = try await index.insert(Password(name: "b", path: "work/b.gpg", plainText: ""))

        await index.delete(path: "work/dev/a.gpg")

        XCTAssertNil(index.entity(path: "work/dev/a.gpg"))
        XCTAssertNil(index.entity(path: "work/dev"))
        XCTAssertNotNil(index.entity(path: "work"))
        XCTAssertEqual(index.numberOfPasswords, 1)
    }

    @MainActor
    func testMarkUnsynced() async throws {
        _ = try await index.insert(Password(name: "a", path: "a.gpg", plainText: ""))
        _ = PasswordEntity.updateAllToSynced(in: controller.viewContext())
        controller.viewContext().refreshAllObjects()

        let entity = await index.markUnsynced(path: "a.gpg")

        XCTAssertEqual(entity?.path, "a.gpg")
        let missing = await index.markUnsynced(path: "missing.gpg")
        XCTAssertNil(missing)

        XCTAssertEqual(index.unsyncedEntities().map(\.path), ["a.gpg"])
    }

    @MainActor
    func testRebuildReplacesIndexWithWorkingTree() async throws {
        let repositoryURL = try makeWorkingTree(paths: ["dir/new.gpg"])
        _ = try await index.insert(Password(name: "old", path: "old.gpg", plainText: ""))

        await index.rebuild(from: repositoryURL)

        XCTAssertNil(index.entity(path: "old.gpg"))
        XCTAssertEqual(index.allPasswords().map(\.path), ["dir/new.gpg"])
    }

    @MainActor
    func testNameAndPathLookups() async throws {
        let entity = try await insert(Password(name: "a", path: "dir/a.gpg", plainText: ""))

        let nameAndPath = await index.nameAndPath(of: entity)
        let name = await index.name(path: "dir/a.gpg")
        let missing = await index.name(path: "missing.gpg")

        XCTAssertEqual(nameAndPath.name, "a")
        XCTAssertEqual(nameAndPath.path, "dir/a.gpg")
        XCTAssertEqual(name, "a")
        XCTAssertNil(missing)
    }

    @MainActor
    func testLookupsFindOldEntitiesUntilRebuildIsSaved() async throws {
        let repositoryURL = try makeWorkingTree(paths: (0 ..< 300).map { "dir/\($0).gpg" })
        let oldEntity = try await insert(Password(name: "old", path: "old/old.gpg", plainText: ""))
        let index = index!
        var isFinished = false
        var counts: Set<Int> = []

        let rebuild = Task {
            await index.rebuild(from: repositoryURL)
            isFinished = true
        }
        while !isFinished {
            counts.insert(index.numberOfPasswords)
            await Task.yield()
        }
        await rebuild.value

        XCTAssertTrue(counts.isSubset(of: [1, 300]), "\(counts)")
        XCTAssertEqual(index.numberOfPasswords, 300)
        XCTAssertEqual(index.children(of: nil).map(\.path), ["dir"])
        XCTAssertEqual(try index.children(of: XCTUnwrap(index.entity(path: "dir"))).count, 300)
        XCTAssertEqual(oldEntity.path, "old/old.gpg")
    }

    @MainActor
    func testChangesWaitForRunningRebuild() async throws {
        let repositoryURL = try makeWorkingTree(paths: ["dir/new.gpg", "dir/deleted.gpg"])
        let index = index!

        async let firstRebuild: Void = index.rebuild(from: repositoryURL)
        async let secondRebuild: Void = index.rebuild(from: repositoryURL)
        await Task.yield()
        await index.delete(path: "dir/deleted.gpg")
        let entity = try await insert(Password(name: "added", path: "dir/added.gpg", plainText: ""))
        _ = await (firstRebuild, secondRebuild)

        XCTAssertFalse(entity.isSynced)
        XCTAssertEqual(entity.parent?.path, "dir")
    }

    @MainActor
    func testChangesAfterRebuildDoNotConflict() async throws {
        let repositoryURL = try makeWorkingTree(paths: ["dir/a.gpg"])
        _ = try await insert(Password(name: "a", path: "dir/a.gpg", plainText: ""))

        await index.rebuild(from: repositoryURL)
        XCTAssertTrue(index.unsyncedEntities().isEmpty)
        await index.markUnsynced(path: "dir/a.gpg")
        XCTAssertEqual(index.unsyncedEntities().map(\.path), ["dir/a.gpg"])
        await index.delete(path: "dir/a.gpg")
        await index.deleteAll()

        XCTAssertEqual(index.numberOfPasswords, 0)
        XCTAssertNil(index.entity(path: "dir"))
    }

    /// The detail screen keeps its entity across a rebuild and sets a downloaded image without saving.
    @MainActor
    func testUnsavedChangeOfReplacedEntityDoesNotBreakLaterChanges() async throws {
        let repositoryURL = try makeWorkingTree(paths: ["a.gpg"])
        let changedBefore = try await insert(Password(name: "a", path: "a.gpg", plainText: ""))
        let changedAfter = try await insert(Password(name: "b", path: "b.gpg", plainText: ""))

        changedBefore.image = Data([1])
        await index.rebuild(from: repositoryURL)
        changedAfter.image = Data([2])
        _ = try await index.insert(Password(name: "c", path: "c.gpg", plainText: ""))

        XCTAssertEqual(index.allPasswords().map(\.path), ["a.gpg", "c.gpg"])
    }

    /// Core Data concurrency assertions are on for tests, so touching the view context off its queue would crash.
    @MainActor
    func testCallableFromBackgroundThread() async throws {
        _ = try await index.insert(Password(name: "a", path: "dir/a.gpg", plainText: ""))
        let done = expectation(description: "background calls")
        nonisolated(unsafe) let index = index!

        DispatchQueue.global().async {
            XCTAssertEqual(index.numberOfPasswords, 1)
            let isFound = index.entity(path: "dir/a.gpg") != nil
            XCTAssertTrue(isFound)
            let isEmpty = index.unsyncedEntities().isEmpty
            XCTAssertFalse(isEmpty)
            done.fulfill()
        }

        await fulfillment(of: [done], timeout: 5)
    }

    @MainActor
    private func insert(_ password: Password) async throws -> PasswordEntity {
        let entity = try await index.insert(password)
        return try XCTUnwrap(entity)
    }

    private func makeWorkingTree(paths: [String]) throws -> URL {
        let repositoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: repositoryURL) }
        for path in paths {
            let url = repositoryURL.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: url)
        }
        return repositoryURL
    }
}
