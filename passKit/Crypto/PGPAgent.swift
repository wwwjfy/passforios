//
//  PGPAgent.swift
//  passKit
//
//  Created by Yishi Lin on 2019/7/17.
//  Copyright © 2019 Bob Sun. All rights reserved.
//

/// Thread-safe: `lock` guards `pgpInterface` and `latestDecryptStatus`. Passphrase requests run outside the lock, since
/// they wait for the user.
public class PGPAgent {
    public static let shared = PGPAgent()

    private let keyStore: KeyStore
    private let lock = NSLock()
    private var pgpInterface: PGPInterface?
    private var latestDecryptStatus = true

    public init(keyStore: KeyStore = AppKeychain.shared) {
        self.keyStore = keyStore
    }

    public func initKeys() throws {
        try lock.withLock {
            try initKeysLocked()
        }
    }

    public func uninitKeys() {
        lock.withLock {
            pgpInterface = nil
        }
    }

    public var isInitialized: Bool {
        lock.withLock {
            pgpInterface != nil
        }
    }

    public func getKeyID() throws -> [String] {
        try lock.withLock {
            try checkAndInitLocked().keyID
        }
    }

    public func getShortKeyID() throws -> [String] {
        try lock.withLock {
            try checkAndInitLocked().shortKeyID.sorted()
        }
    }

    public func decrypt(encryptedData: Data, keyID: String, passphraseProvider: PassphraseProvider) async throws -> Data? {
        let (pgpInterface, keyID, previousDecryptStatus) = try lock.withLock {
            let pgpInterface = try checkAndInitLocked(orThrow: .decryption)
            var keyID = keyID
            if !pgpInterface.containsPrivateKey(with: keyID) {
                if pgpInterface.keyID.count == 1 {
                    keyID = pgpInterface.keyID.first!
                } else {
                    throw AppError.pgpPrivateKeyNotFound(keyID: keyID)
                }
            }
            return (pgpInterface, keyID, beginDecryptLocked())
        }
        let passphrase = await passphrase(for: keyID, previousDecryptStatus: previousDecryptStatus, passphraseProvider: passphraseProvider)
        return try decrypt(encryptedData: encryptedData, using: pgpInterface, keyID: keyID, passphrase: passphrase)
    }

    public func encrypt(plainData: Data, keyID: String) throws -> Data {
        try lock.withLock {
            let pgpInterface = try checkAndInitLocked(orThrow: .encryption)
            var keyID = keyID
            if !pgpInterface.containsPublicKey(with: keyID) {
                if pgpInterface.keyID.count == 1 {
                    keyID = pgpInterface.keyID.first!
                } else {
                    throw AppError.pgpPublicKeyNotFound(keyID: keyID)
                }
            }
            return try pgpInterface.encrypt(plainData: plainData, keyID: keyID)
        }
    }

    public func decrypt(encryptedData: Data, passphraseProvider: PassphraseProvider) async throws -> Data? {
        let (pgpInterface, previousDecryptStatus) = try lock.withLock {
            let previousDecryptStatus = beginDecryptLocked()
            return (try checkAndInitLocked(orThrow: .decryption), previousDecryptStatus)
        }
        let passphrase = await passphrase(for: "", previousDecryptStatus: previousDecryptStatus, passphraseProvider: passphraseProvider)
        return try decrypt(encryptedData: encryptedData, using: pgpInterface, keyID: nil, passphrase: passphrase)
    }

    public func encrypt(plainData: Data) throws -> Data {
        try lock.withLock {
            try checkAndInitLocked(orThrow: .encryption).encrypt(plainData: plainData, keyID: nil)
        }
    }

    public var isPrepared: Bool {
        keyStore.contains(key: PGPKey.PUBLIC.getKeychainKey())
            && keyStore.contains(key: PGPKey.PRIVATE.getKeychainKey())
    }

    /// Uses the stored passphrase unless the previous decryption failed; otherwise asks the user, prefilling the stored one.
    private func passphrase(for keyID: String, previousDecryptStatus: Bool, passphraseProvider: PassphraseProvider) async -> String {
        let keychainKey = AppKeychain.getPGPKeyPassphraseKey(keyID: keyID)
        let storedPassphrase = keyStore.get(for: keychainKey)
        if previousDecryptStatus, let storedPassphrase {
            return storedPassphrase
        }
        let passphrase = await passphraseProvider.passphrase(for: .pgpKey(keyID: keyID), prefill: storedPassphrase) ?? ""
        if Defaults.isRememberPGPPassphraseOn {
            keyStore.add(string: passphrase, for: keychainKey)
        }
        return passphrase
    }

    private func decrypt(encryptedData: Data, using pgpInterface: PGPInterface, keyID: String?, passphrase: String) throws -> Data? {
        try lock.withLock {
            guard let result = try pgpInterface.decrypt(encryptedData: encryptedData, keyID: keyID, passphrase: passphrase) else {
                return nil
            }
            latestDecryptStatus = true
            return result
        }
    }

    /// Marks a decryption as pending and returns the outcome of the previous one.
    private func beginDecryptLocked() -> Bool {
        let previousDecryptStatus = latestDecryptStatus
        latestDecryptStatus = false
        return previousDecryptStatus
    }

    private func initKeysLocked() throws {
        guard let publicKey: String = keyStore.get(for: PGPKey.PUBLIC.getKeychainKey()),
              let privateKey: String = keyStore.get(for: PGPKey.PRIVATE.getKeychainKey()) else {
            pgpInterface = nil
            throw AppError.keyImport
        }
        do {
            pgpInterface = try GopenPGPInterface(publicArmoredKey: publicKey, privateArmoredKey: privateKey)
        } catch {
            pgpInterface = try ObjectivePGPInterface(publicArmoredKey: publicKey, privateArmoredKey: privateKey)
        }
    }

    private func checkAndInitLocked(orThrow error: AppError = .keyImport) throws -> PGPInterface {
        if pgpInterface == nil || !keyStore.contains(key: Globals.pgpKeyPassphrase) {
            try initKeysLocked()
        }
        guard let pgpInterface else {
            throw error
        }
        return pgpInterface
    }
}
