//
//  UnattendedSyncTest.swift
//  PassServicesTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassCrypto
import PassGit
import PassStorage
import PassTestKeys
import XCTest

@testable import PassServices

final class UnattendedSyncTest: XCTestCase {
    private static let fixtureURL = Bundle.module.resourceURL!.appendingPathComponent("Fixtures/password-store-empty.git")

    private var directoryURL: URL!
    private var remoteURL: URL!
    private var settings: InMemorySettings!
    private var keychain: InMemoryAppKeychain!
    private var environment: AppEnvironment!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        remoteURL = directoryURL.appendingPathComponent("remote.git")
        try FileManager.default.copyItem(at: Self.fixtureURL, to: remoteURL)
        // empty in the fixture, so not kept by git
        try FileManager.default.createDirectory(at: remoteURL.appendingPathComponent("objects/pack"), withIntermediateDirectories: true)
        settings = InMemorySettings()
        keychain = InMemoryAppKeychain()
        environment = makeEnvironment(storeName: "store", settings: settings, keychain: keychain)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directoryURL)
        super.tearDown()
    }

    func testFailsWithoutRepository() async {
        keychain.add(string: "secret", for: Globals.gitPassword)

        await assertSyncFails(with: .noRepository)
    }

    func testFailsWithoutPassphraseOfTheAuthenticationMethod() async throws {
        try await clone(into: environment)

        keychain.add(string: "secret", for: Globals.gitSSHPrivateKeyPassphrase)
        await assertSyncFails(with: .noPassphrase)

        keychain.removeContent(for: Globals.gitSSHPrivateKeyPassphrase)
        keychain.add(string: "secret", for: Globals.gitPassword)
        settings.gitAuthenticationMethod = .key
        await assertSyncFails(with: .noPassphrase)
    }

    func testFailedPullKeepsStoredPassword() async throws {
        try await clone(into: environment)
        keychain.add(string: "secret", for: Globals.gitPassword)
        try FileManager.default.removeItem(at: remoteURL)

        await assertSyncFails(with: .pullFailed)

        XCTAssertEqual(keychain.get(for: Globals.gitPassword), "secret")
    }

    func testPushesLocalCommitsAndPullsRemoteOnes() async throws {
        let otherKeychain = InMemoryAppKeychain()
        let other = makeEnvironment(storeName: "other", settings: InMemorySettings(), keychain: otherKeychain)
        for (environment, keychain) in [(environment!, keychain!), (other, otherKeychain)] {
            try await clone(into: environment)
            keychain.add(string: "secret", for: Globals.gitPassword)
        }
        try await Self.addPassword(to: environment)

        try await UnattendedSync(environment: environment).run()
        try await UnattendedSync(environment: other).run()

        let numberOfLocalCommits = await environment.passwordStore.numberOfLocalCommits
        XCTAssertEqual(numberOfLocalCommits, 0)
        XCTAssertNotNil(other.passwordStore.fetchPasswordEntity(with: "test.gpg"))
    }

    private func makeEnvironment(storeName: String, settings: InMemorySettings, keychain: InMemoryAppKeychain) -> AppEnvironment {
        AppEnvironment(
            settings: settings,
            keychain: keychain,
            persistence: .forUnitTests(),
            pasteboard: TestPasteboard(),
            repositoryURL: directoryURL.appendingPathComponent(storeName, isDirectory: true)
        )
    }

    private func clone(into environment: AppEnvironment) async throws {
        try await environment.passwordStore.cloneRepository(remoteRepoURL: remoteURL, branchName: "main")
    }

    @MainActor
    private static func addPassword(to environment: AppEnvironment) async throws {
        try environment.keyFileManager(for: PGPKey.PUBLIC).importKey(from: RSA2048.publicKey)
        try environment.keyFileManager(for: PGPKey.PRIVATE).importKey(from: RSA2048.privateKey)
        try await environment.pgpAgent.initKeys()
        _ = try await environment.passwordStore.add(password: Password(name: "test", path: "test.gpg", plainText: "foobar"))
    }

    private func assertSyncFails(with expected: UnattendedSyncError, file: StaticString = #filePath, line: UInt = #line) async {
        do {
            try await UnattendedSync(environment: environment).run()
            XCTFail("Expected an error", file: file, line: line)
        } catch {
            XCTAssertEqual(error, expected, file: file, line: line)
        }
    }
}
