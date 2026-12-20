//
//  UITestMode.swift
//  passKit
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation
import ObjectiveGit

/// UI test mode, compiled into Debug builds only and enabled by a launch argument.
///
/// When enabled, the app keeps all data in a throwaway directory in its own temporary folder, a separate defaults suite
/// and an in-memory keychain. The real app group container, defaults suite and keychain items are never read or written.
public enum UITestMode {
    public static let launchArgument = "--pass-ui-test-mode"

    public enum EnvironmentKey {
        public static let pgpPublicKey = "PASS_UITEST_PGP_PUBLIC_KEY"
        public static let pgpPrivateKey = "PASS_UITEST_PGP_PRIVATE_KEY"
        public static let pgpPassphrase = "PASS_UITEST_PGP_PASSPHRASE"
        /// JSON object mapping password paths (e.g. `email/work.gpg`) to their plain text.
        public static let passwords = "PASS_UITEST_PASSWORDS"
    }

    public static let isEnabled = isEnabled(arguments: ProcessInfo.processInfo.arguments)

    static let containerURL = FileManager.default.temporaryDirectory.appendingPathComponent("UITestContainer", isDirectory: true)
    static let defaultsSuiteName = Globals.bundleIdentifier + ".uitest"

    static func isEnabled(arguments: [String]) -> Bool {
        #if DEBUG
            arguments.contains(launchArgument)
        #else
            false
        #endif
    }

    /// Wipes the test container and seeds it from `environment`. Does nothing unless test mode is enabled.
    /// Call it at launch, before anything uses `PasswordStore.shared` or `PersistenceController.shared`.
    public static func prepare(environment: [String: String] = ProcessInfo.processInfo.environment) throws {
        #if DEBUG
            guard isEnabled else {
                return
            }
            try resetContainer()
            Defaults.isHidePasswordImagesOn = true
            guard let publicKey = environment[EnvironmentKey.pgpPublicKey],
                  let privateKey = environment[EnvironmentKey.pgpPrivateKey] else {
                return
            }
            try seedKeys(publicKey: publicKey, privateKey: privateKey, passphrase: environment[EnvironmentKey.pgpPassphrase])
            try seedRepository(passwords: decodePasswords(environment[EnvironmentKey.passwords]))
        #endif
    }

    #if DEBUG
        private static func resetContainer() throws {
            let fileManager = FileManager.default
            try? fileManager.removeItem(at: containerURL)
            try fileManager.createDirectory(atPath: Globals.documentPath, withIntermediateDirectories: true)
            try fileManager.createDirectory(atPath: Globals.libraryPath, withIntermediateDirectories: true)
            UserDefaults.standard.removePersistentDomain(forName: defaultsSuiteName)
            AppKeychain.shared.removeAllContent()
        }

        private static func seedKeys(publicKey: String, privateKey: String, passphrase: String?) throws {
            AppKeychain.shared.add(string: publicKey, for: PGPKey.PUBLIC.getKeychainKey())
            AppKeychain.shared.add(string: privateKey, for: PGPKey.PRIVATE.getKeychainKey())
            Defaults.pgpKeySource = .armor
            if let passphrase {
                Defaults.isRememberPGPPassphraseOn = true
                AppKeychain.shared.add(string: passphrase, for: AppKeychain.getPGPKeyPassphraseKey(keyID: ""))
            }
            try PGPAgent.shared.initKeys()
        }

        static func decodePasswords(_ json: String?) throws -> [String: String] {
            guard let data = json?.data(using: .utf8) else {
                return [:]
            }
            return try JSONDecoder().decode([String: String].self, from: data)
        }

        private static func seedRepository(passwords: [String: String]) throws {
            _ = try GTRepository.initializeEmpty(atFileURL: Globals.repositoryURL, options: nil)
            let keyIDs = try PGPAgent.shared.getKeyID().joined(separator: "\n")
            try keyIDs.write(to: Globals.repositoryURL.appendingPathComponent(".gpg-id"), atomically: true, encoding: .utf8)
            let store = PasswordStore.shared
            try store.gitRepository?.add(path: ".gpg-id")
            for (path, plainText) in passwords.sorted(by: { $0.key < $1.key }) {
                let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
                _ = try store.add(password: Password(name: name, path: path, plainText: plainText))
            }
        }
    #endif
}
