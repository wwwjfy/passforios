//
//  UITestModeSetup.swift
//  PassServices
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation
import PassCore
import PassCrypto
import PassGit
import PassStorage

extension UITestMode {
    /// Wipes the test container, the test defaults suite and `keychain`, and creates a repository with
    /// the passwords from `environment` when it has keys to seed. Does nothing unless test mode is enabled. Call it before the store is opened.
    static func reset(settings: Settings, keychain: KeyStore, environment: [String: String] = ProcessInfo.processInfo.environment) throws {
        #if DEBUG
            guard isEnabled else {
                return
            }
            let fileManager = FileManager.default
            try? fileManager.removeItem(at: containerURL)
            try fileManager.createDirectory(atPath: Globals.documentPath, withIntermediateDirectories: true)
            try fileManager.createDirectory(atPath: Globals.libraryPath, withIntermediateDirectories: true)
            UserDefaults.standard.removePersistentDomain(forName: defaultsSuiteName)
            keychain.removeAllContent()
            settings.isHidePasswordImagesOn = true
            if let keys = keys(in: environment) {
                try GitBackend.initializeEmptyRepository(at: Globals.repositoryURL)
                let passwords = try decodePasswords(environment[EnvironmentKey.passwords])
                try seedRepository(passwords: passwords, publicKey: keys.publicKey, privateKey: keys.privateKey, armored: settings.encryptInArmored)
            }
        #endif
    }

    /// Seeds the keys from the process `environment` and indexes the passwords `reset` committed. Does nothing unless test
    /// mode is enabled.
    static func seed(_ appEnvironment: AppEnvironment, from environment: [String: String] = ProcessInfo.processInfo.environment) throws {
        #if DEBUG
            guard isEnabled, let keys = keys(in: environment) else {
                return
            }
            seedKeys(publicKey: keys.publicKey, privateKey: keys.privateKey, passphrase: environment[EnvironmentKey.pgpPassphrase], in: appEnvironment)
            seedIndex(of: appEnvironment)
        #endif
    }

    private static func keys(in environment: [String: String]) -> (publicKey: String, privateKey: String)? {
        guard let publicKey = environment[EnvironmentKey.pgpPublicKey], let privateKey = environment[EnvironmentKey.pgpPrivateKey] else {
            return nil
        }
        return (publicKey, privateKey)
    }

    #if DEBUG
        private static func seedKeys(publicKey: String, privateKey: String, passphrase: String?, in appEnvironment: AppEnvironment) {
            let keychain = appEnvironment.keychain
            keychain.add(string: publicKey, for: PGPKey.PUBLIC.getKeychainKey())
            keychain.add(string: privateKey, for: PGPKey.PRIVATE.getKeychainKey())
            appEnvironment.settings.pgpKeySource = .armor
            if let passphrase {
                appEnvironment.settings.isRememberPGPPassphraseOn = true
                keychain.add(string: passphrase, for: AppKeychain.getPGPKeyPassphraseKey(keyID: ""))
            }
        }

        static func decodePasswords(_ json: String?) throws -> [String: String] {
            guard let data = json?.data(using: .utf8) else {
                return [:]
            }
            return try JSONDecoder().decode([String: String].self, from: data)
        }

        private static func seedRepository(passwords: [String: String], publicKey: String, privateKey: String, armored: Bool) throws {
            let storeURL = Globals.repositoryURL
            let repository = try GitBackend.openRepository(at: storeURL)
            let pgpInterface = try makePGPInterface(publicArmoredKey: publicKey, privateArmoredKey: privateKey)
            var files = try passwords.mapValues { try pgpInterface.encrypt(plainData: Data($0.utf8), keyID: nil, armored: armored) }
            files[".gpg-id"] = Data(pgpInterface.keyID.joined(separator: "\n").utf8)
            for (path, content) in files.sorted(by: { $0.key < $1.key }) {
                let url = storeURL.appendingPathComponent(path)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try content.write(to: url)
                try repository.add(path: path)
            }
            _ = try repository.commit(name: Globals.gitSignatureDefaultName, email: Globals.gitSignatureDefaultEmail, message: "Seed")
        }

        /// The passwords show as not synced, like passwords added in the app.
        private static func seedIndex(of appEnvironment: AppEnvironment) {
            let context = appEnvironment.persistence.viewContext()
            PasswordEntity.initPasswordEntityCoreData(url: appEnvironment.passwordStore.storeURL, in: context)
            PasswordEntity.fetchAll(in: context).forEach { $0.isSynced = false }
            appEnvironment.persistence.save()
        }
    #endif
}
