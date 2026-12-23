//
//  MigrationsTest.swift
//  PassStorageTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import os
import XCTest

@testable import PassStorage

final class MigrationsTest: XCTestCase {
    private var settings: InMemorySettings!
    private var keychain: InMemoryAppKeychain!
    private let ran = OSAllocatedUnfairLock<[Int]>(initialState: [])

    private struct KeyStoreError: Error {}

    /// Fails to store anything.
    private final class FailingKeyStore: KeyStore {
        func add(string _: String?, for _: String) throws {
            throw KeyStoreError()
        }

        func contains(key _: String) -> Bool { false }
        func exists(key _: String) -> Bool { false }
        func get(for _: String) -> String? { nil }
        func removeContent(for _: String) {}
        func removeAllContent() {}
        func removeAllContent(withPrefix _: String) {}
    }

    override func setUp() {
        super.setUp()
        settings = InMemorySettings()
        keychain = InMemoryAppKeychain()
    }

    func testRunsPendingMigrationsInOrderAndRecordsVersion() {
        Migrations(settings: settings, keyStore: keychain, migrations: [migration(2), migration(1)]).run()

        XCTAssertEqual(ran.withLock { $0 }, [1, 2])
        XCTAssertEqual(settings.migrationVersion, 2)
    }

    func testRunsEachMigrationOnlyOnce() {
        Migrations(settings: settings, keyStore: keychain, migrations: [migration(1)]).run()
        Migrations(settings: settings, keyStore: keychain, migrations: [migration(1), migration(2)]).run()
        Migrations(settings: settings, keyStore: keychain, migrations: [migration(1), migration(2)]).run()

        XCTAssertEqual(ran.withLock { $0 }, [1, 2])
        XCTAssertEqual(settings.migrationVersion, 2)
    }

    func testSkipsMigrationsUpToStoredVersion() {
        settings.migrationVersion = 2

        Migrations(settings: settings, keyStore: keychain, migrations: [migration(1), migration(2), migration(3)]).run()

        XCTAssertEqual(ran.withLock { $0 }, [3])
        XCTAssertEqual(settings.migrationVersion, 3)
    }

    func testFailedMigrationStopsTheRunAndRunsAgainNextTime() {
        let failing = OSAllocatedUnfairLock(initialState: true)
        let flaky = Migration(version: 2) { [ran] _, _ in
            ran.withLock { $0.append(2) }
            if failing.withLock({ $0 }) {
                throw KeyStoreError()
            }
        }
        let migrations = [migration(1), flaky, migration(3)]

        Migrations(settings: settings, keyStore: keychain, migrations: migrations).run()

        XCTAssertEqual(ran.withLock { $0 }, [1, 2])
        XCTAssertEqual(settings.migrationVersion, 1)

        failing.withLock { $0 = false }
        Migrations(settings: settings, keyStore: keychain, migrations: migrations).run()

        XCTAssertEqual(ran.withLock { $0 }, [1, 2, 2, 3])
        XCTAssertEqual(settings.migrationVersion, 3)
    }

    func testShippedVersionsAreUniqueAndPositive() {
        let versions = Migrations.all.map(\.version)

        XCTAssertEqual(Set(versions).count, versions.count)
        XCTAssertTrue(versions.allSatisfy { $0 > 0 })
    }

    func testImportLegacyKeyFiles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let publicKeyPath = directory.appendingPathComponent("gpg_key.pub").path
        let missingPath = directory.appendingPathComponent("ssh_key").path
        try "public key".write(toFile: publicKeyPath, atomically: true, encoding: .ascii)
        settings.pgpPublicKeyArmor = "armor"
        settings.pgpPrivateKeyArmor = "armor"
        settings.gitSSHPrivateKeyArmor = "armor"
        try Migrations.importLegacyKeyFiles(
            settings: settings,
            keyStore: keychain,
            files: [(PGPKey.PUBLIC, publicKeyPath), (SSHKey.PRIVATE, missingPath)]
        )

        XCTAssertEqual(keychain.get(for: PGPKey.PUBLIC.getKeychainKey()), "public key")
        XCTAssertFalse(keychain.contains(key: SSHKey.PRIVATE.getKeychainKey()))
        XCTAssertFalse(FileManager.default.fileExists(atPath: publicKeyPath))
        XCTAssertNil(settings.pgpPublicKeyArmor)
        XCTAssertNil(settings.pgpPrivateKeyArmor)
        XCTAssertNil(settings.gitSSHPrivateKeyArmor)
    }

    func testImportLegacyKeyFilesKeepsFilesWhoseKeyCannotBeStored() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let publicKeyPath = directory.appendingPathComponent("gpg_key.pub").path
        try "public key".write(toFile: publicKeyPath, atomically: true, encoding: .ascii)

        XCTAssertThrowsError(
            try Migrations.importLegacyKeyFiles(settings: settings, keyStore: FailingKeyStore(), files: [(PGPKey.PUBLIC, publicKeyPath)])
        )

        XCTAssertTrue(FileManager.default.fileExists(atPath: publicKeyPath))
    }

    func testImportLegacyKeyFilesSkipsUnreadableFiles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let publicKeyPath = directory.appendingPathComponent("gpg_key.pub").path
        try Data([0xC3, 0xA9]).write(to: URL(fileURLWithPath: publicKeyPath))

        try Migrations.importLegacyKeyFiles(settings: settings, keyStore: keychain, files: [(PGPKey.PUBLIC, publicKeyPath)])

        XCTAssertFalse(keychain.contains(key: PGPKey.PUBLIC.getKeychainKey()))
        XCTAssertTrue(FileManager.default.fileExists(atPath: publicKeyPath))
    }

    private func migration(_ version: Int) -> Migration {
        Migration(version: version) { [ran] _, _ in ran.withLock { $0.append(version) } }
    }

    func testImportLegacyPasscode() throws {
        settings.passcodeKey = "1234"

        try PasscodeLock.importLegacyPasscode(settings: settings, keyStore: keychain)

        XCTAssertNil(settings.passcodeKey)
        XCTAssertTrue(PasscodeLock(keyStore: keychain).check(passcode: "1234"))
    }

    func testImportLegacyPasscodeKeepsKeychainPasscodeWithoutLegacyOne() throws {
        PasscodeLock(keyStore: keychain).save(passcode: "5678")

        try PasscodeLock.importLegacyPasscode(settings: settings, keyStore: keychain)

        XCTAssertTrue(PasscodeLock(keyStore: keychain).check(passcode: "5678"))
    }

    func testShippedMigrationsImportLegacyPasscode() {
        settings.passcodeKey = "1234"

        Migrations(settings: settings, keyStore: keychain).run()

        XCTAssertEqual(settings.migrationVersion, Migrations.all.map(\.version).max())
        XCTAssertTrue(PasscodeLock(keyStore: keychain).check(passcode: "1234"))
    }

    func testImportLegacyPasscodeKeepsSettingWhenItCannotBeStored() {
        settings.passcodeKey = "1234"

        XCTAssertThrowsError(try PasscodeLock.importLegacyPasscode(settings: settings, keyStore: FailingKeyStore()))

        XCTAssertEqual(settings.passcodeKey, "1234")
    }

    func testShippedMigrationsAreRetriedWhenThePasscodeCannotBeStored() {
        settings.passcodeKey = "1234"

        Migrations(settings: settings, keyStore: FailingKeyStore()).run()

        XCTAssertEqual(settings.migrationVersion, 1)
        XCTAssertEqual(settings.passcodeKey, "1234")
    }
}
