//
//  UITestModeTest.swift
//  passKitTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import XCTest

@testable import passKit

final class UITestModeTest: XCTestCase {
    func testEnabledOnlyWithLaunchArgument() {
        XCTAssertTrue(UITestMode.isEnabled(arguments: ["Pass", UITestMode.launchArgument]))
        XCTAssertFalse(UITestMode.isEnabled(arguments: ["Pass"]))
        XCTAssertFalse(UITestMode.isEnabled(arguments: ["Pass", "-" + UITestMode.launchArgument]))
    }

    func testDisabledInNormalRuns() throws {
        XCTAssertFalse(UITestMode.isEnabled)
        XCTAssertFalse(AppEnvironment.liveKeychain() is InMemoryAppKeychain)
        XCTAssertNotEqual(Globals.sharedContainerURL, UITestMode.containerURL)

        let marker = UITestMode.containerURL.appendingPathComponent("marker-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: UITestMode.containerURL, withIntermediateDirectories: true)
        try Data().write(to: marker)
        defer { try? FileManager.default.removeItem(at: marker) }
        let processEnvironment = [
            UITestMode.EnvironmentKey.pgpPublicKey: "public",
            UITestMode.EnvironmentKey.pgpPrivateKey: "private",
            UITestMode.EnvironmentKey.passwords: "{}",
        ]
        let settings = InMemorySettings()
        let keychain = DictBasedKeychain()
        keychain.add(string: "value", for: "key")
        let environment = AppEnvironment(
            settings: settings,
            keychain: keychain,
            persistence: .forUnitTests(),
            pasteboard: ExpiringPasteboard(),
            repositoryURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        )

        try UITestMode.reset(settings: settings, keychain: keychain, environment: processEnvironment)
        try UITestMode.seed(environment, from: processEnvironment)

        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path), "reset() must not touch anything outside test mode")
        XCTAssertEqual(keychain.get(for: "key"), "value")
        XCTAssertNil(keychain.get(for: PGPKey.PUBLIC.getKeychainKey()))
        XCTAssertFalse(settings.isHidePasswordImagesOn)
    }

    func testDecodePasswords() throws {
        XCTAssertEqual(try UITestMode.decodePasswords(nil), [:])
        XCTAssertEqual(try UITestMode.decodePasswords(#"{"a/b.gpg":"secret\nuser: x"}"#), ["a/b.gpg": "secret\nuser: x"])
        XCTAssertThrowsError(try UITestMode.decodePasswords("[1]"))
    }

    func testInMemoryKeychain() {
        let keychain = InMemoryAppKeychain()
        keychain.add(string: "1", for: "pgpKeyPassphrase-a")
        keychain.add(string: "2", for: "pgpKeyPassphrase-b")
        keychain.add(string: "3", for: "other")
        XCTAssertTrue(keychain.contains(key: "other"))
        XCTAssertEqual(keychain.get(for: "pgpKeyPassphrase-a"), "1")

        keychain.removeAllContent(withPrefix: "pgpKeyPassphrase-")
        XCTAssertNil(keychain.get(for: "pgpKeyPassphrase-a"))
        XCTAssertNil(keychain.get(for: "pgpKeyPassphrase-b"))
        XCTAssertEqual(keychain.get(for: "other"), "3")

        keychain.add(string: nil, for: "other")
        XCTAssertFalse(keychain.contains(key: "other"))

        keychain.add(string: "4", for: "x")
        keychain.removeContent(for: "x")
        XCTAssertNil(keychain.get(for: "x"))

        keychain.add(string: "5", for: "y")
        keychain.removeAllContent()
        XCTAssertFalse(keychain.contains(key: "y"))
    }
}
