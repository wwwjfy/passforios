//
//  GitBackendTest.swift
//  PassGitTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import XCTest

import PassGit

final class GitBackendTest: XCTestCase {
    private let fileManager = FileManager.default
    private var directories = [URL]()

    private func makeDirectoryURL() -> URL {
        let url = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        directories.append(url)
        return url
    }

    func testOpenMissingDirectoryThrowsRepositoryNotSet() {
        XCTAssertThrowsError(try GitBackend.openRepository(at: makeDirectoryURL())) {
            XCTAssertEqual($0 as? AppError, .repositoryNotSet)
        }
    }

    func testInitializeEmptyThenOpen() throws {
        let url = makeDirectoryURL()
        try GitBackend.initializeEmptyRepository(at: url)

        let repository = try GitBackend.openRepository(at: url)
        XCTAssertEqual(repository.numberOfCommits(), 0)
        let commit = try repository.commit(name: "name", email: "email@email.com", message: "first")
        XCTAssertEqual(try repository.getRecentCommits(count: 5), [commit])
    }

    func testCloneHasTheOriginCommitsAndFiles() throws {
        let originURL = makeDirectoryURL()
        try GitBackend.initializeEmptyRepository(at: originURL)
        let origin = try GitBackend.openRepository(at: originURL)
        try "content".write(to: originURL.appendingPathComponent("file"), atomically: true, encoding: .utf8)
        try origin.add(path: "file")
        let commit = try origin.commit(name: "name", email: "email@email.com", message: "add file")

        let cloneURL = makeDirectoryURL()
        let clone = try GitBackend.cloneRepository(
            from: originURL,
            to: cloneURL,
            branchName: "master",
            options: GitCredentialOptions(),
            transferProgressBlock: { _, _ in },
            checkoutProgressBlock: { _ in }
        )

        XCTAssertEqual(try clone.getRecentCommits(count: 1), [commit])
        XCTAssertEqual(try clone.getLocalCommits(), [])
        XCTAssertTrue(fileManager.fileExists(atPath: cloneURL.appendingPathComponent("file").path))
    }

    override func tearDownWithError() throws {
        directories.forEach { try? fileManager.removeItem(at: $0) }
        try super.tearDownWithError()
    }
}
