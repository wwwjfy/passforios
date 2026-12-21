//
//  AppEnvironment.swift
//  PassServices
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation
import PassCrypto
import PassStorage

/// The shared services of one process. The composition root (the app delegate, or an extension's principal class)
/// builds it once and hands it to the objects that need it.
public final class AppEnvironment: Sendable {
    public let settings: Settings
    public let keychain: KeyStore
    public let persistence: PersistenceController
    public let pgpAgent: PGPAgent
    public let passcodeLock: PasscodeLock
    public let passwordStore: PasswordStore
    public let pasteboard: any Pasteboard

    public init(
        settings: Settings,
        keychain: KeyStore,
        persistence: PersistenceController,
        pasteboard: any Pasteboard,
        repositoryURL: URL = Globals.repositoryURL
    ) {
        self.settings = settings
        self.keychain = keychain
        self.persistence = persistence
        self.pasteboard = pasteboard
        self.pgpAgent = PGPAgent(keyStore: keychain, settings: settings)
        self.passcodeLock = PasscodeLock(keyStore: keychain)
        self.passwordStore = PasswordStore(
            url: repositoryURL,
            settings: settings,
            index: PasswordIndex(persistence: persistence),
            secrets: SecretsStore(keyStore: keychain),
            pgpAgent: pgpAgent,
            passcodeLock: passcodeLock
        )
    }

    /// The real services, backed by the app group. Check `Globals.startupError` first, and build it only once per
    /// process: it runs the pending data migrations and opens the Core Data store.
    /// `pasteboard` is nil in processes that never copy (the Shortcuts extension).
    public static func makeLive(pasteboard: (any Pasteboard)? = nil) -> AppEnvironment {
        let settings = Defaults
        let keychain = liveKeychain()
        do {
            try UITestMode.reset(settings: settings, keychain: keychain)
        } catch {
            fatalError("UI test mode setup failed: \(error)")
        }
        Migrations(settings: settings, keyStore: keychain).run()
        let environment = AppEnvironment(settings: settings, keychain: keychain, persistence: PersistenceController(), pasteboard: pasteboard ?? DiscardingPasteboard())
        do {
            try UITestMode.seed(environment)
        } catch {
            fatalError("UI test mode setup failed: \(error)")
        }
        return environment
    }

    static func liveKeychain() -> KeyStore {
        UITestMode.isEnabled ? InMemoryAppKeychain() : AppKeychain()
    }

    /// Imports keys into the keychain from the key's file-sharing path.
    public func keyFileManager(for keyType: CryptographicKey) -> KeyFileManager {
        KeyFileManager(keyType: keyType, keyPath: keyType.getFileSharingPath(), keyHandler: keychain.add)
    }
}
