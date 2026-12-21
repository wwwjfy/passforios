//
//  PasswordCryptoTest.swift
//  PassServicesTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassCrypto
import PassStorage
import PassTestKeys
import PassTestSupport
import XCTest

@testable import PassServices

final class PasswordCryptoTest: XCTestCase {
    private var storeURL: URL!
    private var crypto: PasswordCrypto!

    override func setUpWithError() throws {
        try super.setUpWithError()
        storeURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: storeURL.appendingPathComponent("work/project"), withIntermediateDirectories: true)
        crypto = Self.makeCrypto(storeURL: storeURL)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: storeURL)
        try super.tearDownWithError()
    }

    func testGPGIDWithoutAnyFileIsEmpty() {
        XCTAssertEqual(crypto.gpgID(for: storeURL.appendingPathComponent("work/project/github.com.gpg")), "")
        XCTAssertEqual(crypto.gpgID(for: storeURL.appendingPathComponent("top.gpg")), "")
    }

    func testGPGIDAtStoreRoot() throws {
        try writeGPGID("ROOTKEY\n", in: "")

        XCTAssertEqual(crypto.gpgID(for: storeURL.appendingPathComponent("work/project/github.com.gpg")), "ROOTKEY")
        XCTAssertEqual(crypto.gpgID(for: storeURL.appendingPathComponent("top.gpg")), "ROOTKEY")
    }

    func testGPGIDUsesNearestFile() throws {
        try writeGPGID("ROOTKEY", in: "")
        try writeGPGID("WORKKEY1\nWORKKEY2\n", in: "work")

        XCTAssertEqual(crypto.gpgID(for: storeURL.appendingPathComponent("work/project/github.com.gpg")), "WORKKEY1\nWORKKEY2")
        XCTAssertEqual(crypto.gpgID(for: storeURL.appendingPathComponent("other/site.gpg")), "ROOTKEY")
    }

    func testGPGIDIgnoresFilesAboveStoreRoot() throws {
        let parent = storeURL.appendingPathComponent("parent", isDirectory: true)
        let nestedStore = parent.appendingPathComponent("store", isDirectory: true)
        try FileManager.default.createDirectory(at: nestedStore, withIntermediateDirectories: true)
        try "PARENTKEY".write(to: parent.appendingPathComponent(".gpg-id"), atomically: true, encoding: .utf8)

        let nestedCrypto = Self.makeCrypto(storeURL: nestedStore)

        XCTAssertEqual(nestedCrypto.gpgID(for: nestedStore.appendingPathComponent("dir/site.gpg")), "")
    }

    func testGPGIDOutsideStoreTerminates() {
        XCTAssertEqual(crypto.gpgID(for: URL(fileURLWithPath: "/nonexistent/dir/site.gpg")), "")
    }

    func testStoreURLWithTrailingSlash() throws {
        try writeGPGID("ROOTKEY", in: "")
        let crypto = Self.makeCrypto(storeURL: URL(fileURLWithPath: storeURL.path + "/"))

        XCTAssertEqual(crypto.gpgID(for: storeURL.appendingPathComponent("work/site.gpg")), "ROOTKEY")
    }

    private func writeGPGID(_ content: String, in directory: String) throws {
        let directoryURL = storeURL.appendingPathComponent(directory, isDirectory: true)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try content.write(to: directoryURL.appendingPathComponent(".gpg-id"), atomically: true, encoding: .utf8)
    }

    private static func makeCrypto(storeURL: URL) -> PasswordCrypto {
        let settings = InMemorySettings()
        return PasswordCrypto(storeURL: storeURL, pgpAgent: PGPAgent(keyStore: InMemoryAppKeychain(), settings: settings), settings: settings)
    }
}
