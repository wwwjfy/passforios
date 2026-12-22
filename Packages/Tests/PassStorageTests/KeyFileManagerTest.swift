//
//  KeyFileManagerTest.swift
//  PassStorageTests
//
//  Created by Danny Moesch on 01.07.19.
//  Copyright © 2019 Bob Sun. All rights reserved.
//

import PassCore
import XCTest

@testable import PassStorage

final class KeyFileManagerTest: XCTestCase {
    private static let filePath = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("test.txt").path
    private static let keyFileManager = KeyFileManager(keyType: PGPKey.PUBLIC, keyPath: filePath) { _, _ in }

    override func tearDown() {
        try? FileManager.default.removeItem(atPath: Self.filePath)
        super.tearDown()
    }

    func testImportKeyFromFileSharing() throws {
        let fileContent = "content".data(using: .ascii)
        let keychain = InMemoryAppKeychain()
        let keyFileManager = KeyFileManager(keyType: PGPKey.PRIVATE, keyPath: Self.filePath, keyHandler: keychain.add)

        FileManager.default.createFile(atPath: Self.filePath, contents: fileContent, attributes: nil)
        try keyFileManager.importKeyFromFileSharing()

        XCTAssertFalse(FileManager.default.fileExists(atPath: Self.filePath))
        XCTAssertEqual(keychain.get(for: PGPKey.PRIVATE.getKeychainKey()), "content")
    }

    func testReadKeyFromFileSharingKeepsFileUntilRemoved() throws {
        FileManager.default.createFile(atPath: Self.filePath, contents: Data("content".utf8), attributes: nil)

        XCTAssertEqual(try Self.keyFileManager.readKeyFromFileSharing(), "content")
        XCTAssertTrue(FileManager.default.fileExists(atPath: Self.filePath))

        try Self.keyFileManager.removeKeyFileFromFileSharing()
        XCTAssertFalse(FileManager.default.fileExists(atPath: Self.filePath))
    }

    func testReadKeyFromURL() async throws {
        FileManager.default.createFile(atPath: Self.filePath, contents: Data("content".utf8), attributes: nil)

        let key = try await KeyFileManager.readKey(from: URL(fileURLWithPath: Self.filePath))

        XCTAssertEqual(key, "content")
    }

    func testErrorReadingFile() throws {
        XCTAssertThrowsError(try Self.keyFileManager.importKeyFromFileSharing())
    }

    func testImportKeyFromURL() async throws {
        let fileContent = "content".data(using: .ascii)
        let url = URL(fileURLWithPath: Self.filePath)
        let keychain = InMemoryAppKeychain()
        let keyFileManager = KeyFileManager(keyType: PGPKey.PRIVATE, keyPath: Self.filePath, keyHandler: keychain.add)

        FileManager.default.createFile(atPath: Self.filePath, contents: fileContent, attributes: nil)
        try await keyFileManager.importKey(from: url)

        XCTAssertEqual(keychain.get(for: PGPKey.PRIVATE.getKeychainKey()), "content")
    }

    func testImportKeyFromString() throws {
        let string = "content"
        let keychain = InMemoryAppKeychain()
        let keyFileManager = KeyFileManager(keyType: PGPKey.PRIVATE, keyPath: Self.filePath, keyHandler: keychain.add)

        try keyFileManager.importKey(from: string)

        XCTAssertEqual(keychain.get(for: PGPKey.PRIVATE.getKeychainKey()), string)
    }

    func testImportKeyFromNonAsciiString() throws {
        XCTAssertThrowsError(try Self.keyFileManager.importKey(from: "≠")) {
            XCTAssertEqual($0 as! AppError, AppError.encoding)
        }
    }

    func testFileExists() {
        FileManager.default.createFile(atPath: Self.filePath, contents: nil, attributes: nil)

        XCTAssertTrue(Self.keyFileManager.doesKeyFileExist())
    }

    func testFileDoesNotExist() {
        XCTAssertFalse(Self.keyFileManager.doesKeyFileExist())
    }
}
