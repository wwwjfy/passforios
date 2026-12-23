//
//  PGPAgent.swift
//  PassCrypto
//
//  Created by Yishi Lin on 2019/7/17.
//  Copyright © 2019 Bob Sun. All rights reserved.
//

import Foundation
import PassCore
import PassStorage

/// Encrypts and decrypts with the keys in `keyStore`. While a passphrase is requested from the user, other calls run.
public actor PGPAgent {
    private nonisolated let keyStore: KeyStore
    private let settings: Settings
    private var pgpInterface: PGPInterface?
    private var latestDecryptStatus = true

    public init(keyStore: KeyStore, settings: Settings) {
        self.keyStore = keyStore
        self.settings = settings
    }

    public func initKeys() throws {
        guard let publicKey: String = keyStore.get(for: PGPKey.PUBLIC.getKeychainKey()),
              let privateKey: String = keyStore.get(for: PGPKey.PRIVATE.getKeychainKey()) else {
            pgpInterface = nil
            throw AppError.keyImport
        }
        pgpInterface = try makePGPInterface(publicArmoredKey: publicKey, privateArmoredKey: privateKey)
    }

    /// Stores the keys and forgets remembered passphrases only if both keys load; otherwise the stored keys and passphrases
    /// stay. A `nil` private key leaves the stored one untouched, readable or not; an empty one is stored only if there is
    /// none. An empty private key is allowed (YubiKey only); any other new private text must yield at least one private key. The public text must not hold private keys.
    public func importKeys(publicArmoredKey: String, privateArmoredKey newPrivateArmoredKey: String?) throws {
        let privateArmoredKey = newPrivateArmoredKey ?? keyStore.get(for: PGPKey.PRIVATE.getKeychainKey()) ?? ""
        guard (publicArmoredKey + privateArmoredKey).unicodeScalars.allSatisfy(\.isASCII) else {
            throw AppError.encoding
        }
        let pgpInterface = try makePGPInterface(publicArmoredKey: publicArmoredKey, privateArmoredKey: privateArmoredKey)
        guard !pgpInterface.keyID.isEmpty, pgpInterface.hasPublicKeysOnly,
              newPrivateArmoredKey == nil || pgpInterface.hasWellFormedPrivateKeys else {
            throw AppError.keyImport
        }
        let privateArmoredKeyToStore = newPrivateArmoredKey ?? (isKnownMissing(PGPKey.PRIVATE) ? "" : nil)
        try storeKeys(publicArmoredKey: publicArmoredKey, privateArmoredKey: privateArmoredKeyToStore)
        keyStore.removeAllContent(withPrefix: Globals.pgpKeyPassphrase)
        self.pgpInterface = pgpInterface
    }

    /// Puts the previous public key back if the private key cannot be stored. A previous key that exists, or may
    /// exist, but cannot be read is left replaced rather than deleted.
    private func storeKeys(publicArmoredKey: String, privateArmoredKey: String?) throws {
        let previousPublicKey = keyStore.get(for: PGPKey.PUBLIC.getKeychainKey())
        let canRestorePublicKey = previousPublicKey != nil || isKnownMissing(PGPKey.PUBLIC)
        try keyStore.add(string: publicArmoredKey, for: PGPKey.PUBLIC.getKeychainKey())
        guard let privateArmoredKey else {
            return
        }
        do {
            try keyStore.add(string: privateArmoredKey, for: PGPKey.PRIVATE.getKeychainKey())
        } catch {
            if canRestorePublicKey {
                try? keyStore.add(string: previousPublicKey, for: PGPKey.PUBLIC.getKeychainKey())
            }
            throw error
        }
    }

    /// `false` also when the key store fails to look the key up.
    private func isKnownMissing(_ key: PGPKey) -> Bool {
        (try? keyStore.exists(key: key.getKeychainKey())) == false
    }

    public func uninitKeys() {
        pgpInterface = nil
    }

    public var isInitialized: Bool {
        pgpInterface != nil
    }

    public func getKeyID() throws -> [String] {
        try checkAndInit().keyID
    }

    public func getShortKeyID() throws -> [String] {
        try checkAndInit().shortKeyID.sorted()
    }

    public func decrypt(encryptedData: Data, keyID: String, passphraseProvider: PassphraseProvider) async throws -> Data? {
        let pgpInterface = try checkAndInit(orThrow: .decryption)
        var keyID = keyID
        if !pgpInterface.containsPrivateKey(with: keyID) {
            if pgpInterface.keyID.count == 1 {
                keyID = pgpInterface.keyID.first!
            } else {
                throw AppError.pgpPrivateKeyNotFound(keyID: keyID)
            }
        }
        let previousDecryptStatus = beginDecrypt()
        let passphrase = try await passphrase(for: keyID, previousDecryptStatus: previousDecryptStatus, passphraseProvider: passphraseProvider)
        return try decrypt(encryptedData: encryptedData, using: pgpInterface, keyID: keyID, passphrase: passphrase)
    }

    public func encrypt(plainData: Data, keyID: String) throws -> Data {
        let pgpInterface = try checkAndInit(orThrow: .encryption)
        var keyID = keyID
        if !pgpInterface.containsPublicKey(with: keyID) {
            if pgpInterface.keyID.count == 1 {
                keyID = pgpInterface.keyID.first!
            } else {
                throw AppError.pgpPublicKeyNotFound(keyID: keyID)
            }
        }
        return try pgpInterface.encrypt(plainData: plainData, keyID: keyID, armored: settings.encryptInArmored)
    }

    public func decrypt(encryptedData: Data, passphraseProvider: PassphraseProvider) async throws -> Data? {
        let previousDecryptStatus = beginDecrypt()
        let pgpInterface = try checkAndInit(orThrow: .decryption)
        let passphrase = try await passphrase(for: "", previousDecryptStatus: previousDecryptStatus, passphraseProvider: passphraseProvider)
        return try decrypt(encryptedData: encryptedData, using: pgpInterface, keyID: nil, passphrase: passphrase)
    }

    public func encrypt(plainData: Data) throws -> Data {
        try checkAndInit(orThrow: .encryption).encrypt(plainData: plainData, keyID: nil, armored: settings.encryptInArmored)
    }

    public nonisolated var isPrepared: Bool {
        keyStore.contains(key: PGPKey.PUBLIC.getKeychainKey())
            && keyStore.contains(key: PGPKey.PRIVATE.getKeychainKey())
    }

    /// Uses the stored passphrase unless the previous decryption failed; otherwise asks the user, prefilling the stored one.
    /// Throws `CancellationError` if the user gives no answer, keeping the stored passphrase.
    private func passphrase(for keyID: String, previousDecryptStatus: Bool, passphraseProvider: PassphraseProvider) async throws -> String {
        let keychainKey = AppKeychain.getPGPKeyPassphraseKey(keyID: keyID)
        let storedPassphrase = keyStore.get(for: keychainKey) ?? passphraseStoredForLongKeyID(of: keyID)
        if previousDecryptStatus, let storedPassphrase {
            return storedPassphrase
        }
        guard let passphrase = await passphraseProvider.passphrase(for: .pgpKey(keyID: keyID), prefill: storedPassphrase) else {
            throw CancellationError()
        }
        if settings.isRememberPGPPassphraseOn {
            try? keyStore.add(string: passphrase, for: keychainKey)
        }
        return passphrase
    }

    /// Earlier versions read some keys with ObjectivePGP, which identified them by the end of their fingerprint.
    private func passphraseStoredForLongKeyID(of fingerprint: String) -> String? {
        fingerprint.count == 40 ? keyStore.get(for: AppKeychain.getPGPKeyPassphraseKey(keyID: String(fingerprint.suffix(16)))) : nil
    }

    private func decrypt(encryptedData: Data, using pgpInterface: PGPInterface, keyID: String?, passphrase: String) throws -> Data? {
        guard let result = try pgpInterface.decrypt(encryptedData: encryptedData, keyID: keyID, passphrase: passphrase) else {
            return nil
        }
        latestDecryptStatus = true
        return result
    }

    /// Marks a decryption as pending and returns the outcome of the previous one.
    private func beginDecrypt() -> Bool {
        let previousDecryptStatus = latestDecryptStatus
        latestDecryptStatus = false
        return previousDecryptStatus
    }

    private func checkAndInit(orThrow error: AppError = .keyImport) throws -> PGPInterface {
        if pgpInterface == nil || !keyStore.contains(key: Globals.pgpKeyPassphrase) {
            try initKeys()
        }
        guard let pgpInterface else {
            throw error
        }
        return pgpInterface
    }
}
