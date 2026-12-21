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
    /// Wipes the test container, the test defaults suite and `keychain`, and creates an empty repository when
    /// `environment` has keys to seed. Does nothing unless test mode is enabled. Call it before the store is opened.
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
            if keys(in: environment) != nil {
                try GitBackend.initializeEmptyRepository(at: Globals.repositoryURL)
            }
        #endif
    }

    /// Seeds keys and passwords from the process `environment` into the store `reset` created. Does nothing unless test
    /// mode is enabled.
    static func seed(_ appEnvironment: AppEnvironment, from environment: [String: String] = ProcessInfo.processInfo.environment) throws {
        #if DEBUG
            guard isEnabled, let keys = keys(in: environment) else {
                return
            }
            try seedKeys(publicKey: keys.publicKey, privateKey: keys.privateKey, passphrase: environment[EnvironmentKey.pgpPassphrase], in: appEnvironment)
            try seedRepository(passwords: decodePasswords(environment[EnvironmentKey.passwords]), in: appEnvironment)
        #endif
    }

    private static func keys(in environment: [String: String]) -> (publicKey: String, privateKey: String)? {
        guard let publicKey = environment[EnvironmentKey.pgpPublicKey], let privateKey = environment[EnvironmentKey.pgpPrivateKey] else {
            return nil
        }
        return (publicKey, privateKey)
    }

    #if DEBUG
        private static func seedKeys(publicKey: String, privateKey: String, passphrase: String?, in appEnvironment: AppEnvironment) throws {
            let keychain = appEnvironment.keychain
            keychain.add(string: publicKey, for: PGPKey.PUBLIC.getKeychainKey())
            keychain.add(string: privateKey, for: PGPKey.PRIVATE.getKeychainKey())
            appEnvironment.settings.pgpKeySource = .armor
            if let passphrase {
                appEnvironment.settings.isRememberPGPPassphraseOn = true
                keychain.add(string: passphrase, for: AppKeychain.getPGPKeyPassphraseKey(keyID: ""))
            }
            try appEnvironment.pgpAgent.initKeys()
        }

        static func decodePasswords(_ json: String?) throws -> [String: String] {
            guard let data = json?.data(using: .utf8) else {
                return [:]
            }
            return try JSONDecoder().decode([String: String].self, from: data)
        }

        private static func seedRepository(passwords: [String: String], in appEnvironment: AppEnvironment) throws {
            let store = appEnvironment.passwordStore
            let keyIDs = try appEnvironment.pgpAgent.getKeyID().joined(separator: "\n")
            try keyIDs.write(to: store.storeURL.appendingPathComponent(".gpg-id"), atomically: true, encoding: .utf8)
            try store.gitRepository?.add(path: ".gpg-id")
            for (path, plainText) in passwords.sorted(by: { $0.key < $1.key }) {
                let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
                _ = try store.add(password: Password(name: name, path: path, plainText: plainText))
            }
        }
    #endif
}
