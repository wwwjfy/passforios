//
//  Migrations.swift
//  PassStorage
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation

/// A one-time data migration. Versions only grow; never renumber or remove a shipped migration.
struct Migration: Sendable {
    let version: Int
    let run: @Sendable (Settings, KeyStore) -> Void
}

/// Runs the migrations newer than `Settings.migrationVersion` in version order and records each one as done.
public struct Migrations {
    static let all = [
        // App Store update: v0.5.1 -> v0.6.0
        Migration(version: 1) { settings, keyStore in
            importLegacyKeyFiles(settings: settings, keyStore: keyStore)
        },
        // Passcode kept in the settings by early versions
        Migration(version: 2, run: PasscodeLock.importLegacyPasscode),
    ]

    static let legacyKeyFiles: [(key: CryptographicKey, path: String)] = [
        (PGPKey.PUBLIC, Globals.pgpPublicKeyPath),
        (PGPKey.PRIVATE, Globals.pgpPrivateKeyPath),
        (SSHKey.PRIVATE, Globals.gitSSHPrivateKeyPath),
    ]

    private let settings: Settings
    private let keyStore: KeyStore
    private let migrations: [Migration]

    public init(settings: Settings, keyStore: KeyStore) {
        self.init(settings: settings, keyStore: keyStore, migrations: Self.all)
    }

    init(settings: Settings, keyStore: KeyStore, migrations: [Migration]) {
        self.settings = settings
        self.keyStore = keyStore
        self.migrations = migrations.sorted { $0.version < $1.version }
    }

    public func run() {
        for migration in migrations where migration.version > settings.migrationVersion {
            migration.run(settings, keyStore)
            settings.migrationVersion = migration.version
        }
    }

    /// Moves keys that versions before 0.6.0 kept in files and settings into the keychain.
    static func importLegacyKeyFiles(settings: Settings, keyStore: KeyStore, files: [(key: CryptographicKey, path: String)] = legacyKeyFiles) {
        for (key, path) in files {
            try? KeyFileManager(keyType: key, keyPath: path, keyHandler: keyStore.add).importKeyFromFileSharing()
        }
        settings.pgpPublicKeyArmor = nil
        settings.pgpPrivateKeyArmor = nil
        settings.gitSSHPrivateKeyArmor = nil
    }
}
