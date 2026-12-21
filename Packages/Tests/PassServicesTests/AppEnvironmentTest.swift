//
//  AppEnvironmentTest.swift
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

final class AppEnvironmentTest: XCTestCase {
    private var settings: InMemorySettings!
    private var keychain: InMemoryAppKeychain!
    private var repositoryURL: URL!
    private var environment: AppEnvironment!

    override func setUp() {
        super.setUp()
        settings = InMemorySettings()
        keychain = InMemoryAppKeychain()
        repositoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        environment = AppEnvironment(
            settings: settings,
            keychain: keychain,
            persistence: .forUnitTests(),
            pasteboard: TestPasteboard(),
            repositoryURL: repositoryURL
        )
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: repositoryURL)
        super.tearDown()
    }

    func testServicesUseTheInjectedKeychain() throws {
        environment.passcodeLock.save(passcode: "1234")
        XCTAssertNotNil(keychain.get(for: PasscodeLock.identifier))

        XCTAssertFalse(environment.pgpAgent.isPrepared)
        try environment.keyFileManager(for: PGPKey.PUBLIC).importKey(from: RSA2048.publicKey)
        try environment.keyFileManager(for: PGPKey.PRIVATE).importKey(from: RSA2048.privateKey)
        XCTAssertEqual(keychain.get(for: PGPKey.PUBLIC.getKeychainKey()), RSA2048.publicKey)
        XCTAssertTrue(environment.pgpAgent.isPrepared)

        environment.passwordStore.gitPassword = "secret"
        XCTAssertEqual(keychain.get(for: Globals.gitPassword), "secret")
    }

    func testPasswordStoreUsesTheInjectedSettingsAndURL() {
        XCTAssertEqual(environment.passwordStore.storeURL, repositoryURL)
        settings.lastSyncedTime = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(environment.passwordStore.lastSyncedTime, Date(timeIntervalSince1970: 0))
        settings.gitSignatureName = "Tester"
        XCTAssertEqual(environment.passwordStore.gitSignatureForNow?.name, "Tester")
    }

    func testEraseResetsTheSharedServices() async throws {
        try environment.keyFileManager(for: PGPKey.PUBLIC).importKey(from: RSA2048.publicKey)
        try environment.keyFileManager(for: PGPKey.PRIVATE).importKey(from: RSA2048.privateKey)
        try await environment.pgpAgent.initKeys()
        environment.passcodeLock.save(passcode: "1234")
        settings.gitUsername = "user"

        await environment.passwordStore.erase()

        let isInitialized = await environment.pgpAgent.isInitialized
        XCTAssertFalse(isInitialized)
        XCTAssertFalse(environment.passcodeLock.hasPasscode)
        XCTAssertFalse(keychain.contains(key: PGPKey.PUBLIC.getKeychainKey()))
        XCTAssertEqual(settings.gitUsername, InMemorySettings().gitUsername)
    }
}
