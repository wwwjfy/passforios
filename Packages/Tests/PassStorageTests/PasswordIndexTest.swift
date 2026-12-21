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

    func testInsertCreatesMissingDirectories() throws {
        let entity = try XCTUnwrap(index.insert(Password(name: "github.com", path: "work/dev/github.com.gpg", plainText: "")))

        XCTAssertEqual(entity.name, "github.com")
        XCTAssertFalse(entity.isDir)
        XCTAssertEqual(entity.parent?.path, "work/dev")
        XCTAssertEqual(entity.parent?.parent?.path, "work")
        XCTAssertNil(entity.parent?.parent?.parent)
        XCTAssertEqual(index.numberOfPasswords, 1)
        XCTAssertEqual(index.children(of: nil).map(\.path), ["work"])
        XCTAssertTrue(index.entity(path: "work/dev")!.isDir)
    }

    func testInsertReusesDirectoryAndMarksItUnsynced() throws {
        _ = try index.insert(Password(name: "a", path: "work/a.gpg", plainText: ""))
        _ = PasswordEntity.updateAllToSynced(in: controller.viewContext())
        controller.viewContext().refreshAllObjects()
        XCTAssertTrue(index.unsyncedEntities().isEmpty)

        let entity = try XCTUnwrap(index.insert(Password(name: "b", path: "work/b.gpg", plainText: "")))

        let directory = try XCTUnwrap(index.entity(path: "work"))
        XCTAssertEqual(entity.parent, directory)
        XCTAssertFalse(directory.isSynced)
        XCTAssertEqual(Set(index.unsyncedEntities().map(\.path)), ["work", "work/b.gpg"])
    }

    func testInsertDuplicateThrows() throws {
        let password = Password(name: "a", path: "a.gpg", plainText: "")
        _ = try index.insert(password)

        XCTAssertThrowsError(try index.insert(password)) { error in
            XCTAssertEqual(error as? AppError, .passwordDuplicated)
        }
    }

    func testDeleteRemovesEmptyAncestors() throws {
        _ = try index.insert(Password(name: "a", path: "work/dev/a.gpg", plainText: ""))
        _ = try index.insert(Password(name: "b", path: "work/b.gpg", plainText: ""))

        index.delete(path: "work/dev/a.gpg")

        XCTAssertNil(index.entity(path: "work/dev/a.gpg"))
        XCTAssertNil(index.entity(path: "work/dev"))
        XCTAssertNotNil(index.entity(path: "work"))
        XCTAssertEqual(index.numberOfPasswords, 1)
    }

    func testMarkUnsynced() throws {
        _ = try index.insert(Password(name: "a", path: "a.gpg", plainText: ""))
        _ = PasswordEntity.updateAllToSynced(in: controller.viewContext())
        controller.viewContext().refreshAllObjects()

        let entity = index.markUnsynced(path: "a.gpg")

        XCTAssertEqual(entity?.path, "a.gpg")
        XCTAssertNil(index.markUnsynced(path: "missing.gpg"))

        XCTAssertEqual(index.unsyncedEntities().map(\.path), ["a.gpg"])
    }

    func testRebuildReplacesIndexWithWorkingTree() throws {
        let repositoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: repositoryURL) }
        try FileManager.default.createDirectory(at: repositoryURL.appendingPathComponent("dir"), withIntermediateDirectories: true)
        try Data().write(to: repositoryURL.appendingPathComponent("dir/new.gpg"))
        _ = try index.insert(Password(name: "old", path: "old.gpg", plainText: ""))

        index.rebuild(from: repositoryURL)

        XCTAssertNil(index.entity(path: "old.gpg"))
        XCTAssertEqual(index.allPasswords().map(\.path), ["dir/new.gpg"])
    }

    func testNameAndPathLookups() async throws {
        let entity = try XCTUnwrap(index.insert(Password(name: "a", path: "dir/a.gpg", plainText: "")))

        let nameAndPath = await index.nameAndPath(of: entity)
        let name = await index.name(path: "dir/a.gpg")
        let missing = await index.name(path: "missing.gpg")

        XCTAssertEqual(nameAndPath.name, "a")
        XCTAssertEqual(nameAndPath.path, "dir/a.gpg")
        XCTAssertEqual(name, "a")
        XCTAssertNil(missing)
    }

    /// Core Data concurrency assertions are on for tests, so touching the view context off its queue would crash.
    func testCallableFromBackgroundThread() throws {
        _ = try index.insert(Password(name: "a", path: "dir/a.gpg", plainText: ""))
        let done = expectation(description: "background calls")
        let index = index!

        DispatchQueue.global().async {
            XCTAssertEqual(index.numberOfPasswords, 1)
            let isFound = index.entity(path: "dir/a.gpg") != nil
            XCTAssertTrue(isFound)
            index.markUnsynced(path: "dir/a.gpg")
            done.fulfill()
        }

        wait(for: [done], timeout: 5)
    }
}
