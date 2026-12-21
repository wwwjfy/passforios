//
//  UITestModeSetupTest.swift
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

final class UITestModeTest: XCTestCase {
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
        let keychain = InMemoryAppKeychain()
        keychain.add(string: "value", for: "key")
        let environment = AppEnvironment(
            settings: settings,
            keychain: keychain,
            persistence: .forUnitTests(),
            pasteboard: TestPasteboard(),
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
}
