//
//  GopenPGPInterface.swift
//  PassCrypto
//
//  Created by Danny Moesch on 08.09.19.
//  Copyright © 2019 Bob Sun. All rights reserved.
//

import Foundation
import Gopenpgp
import PassCore

struct GopenPGPInterface: PGPInterface {
    private static let errorMapping: [String: Error] = [
        "gopenpgp: error in unlocking key: openpgp: invalid data: private key checksum failure": AppError.wrongPassphrase,
        "gopenpgp: error in reading message: openpgp: incorrect key": AppError.keyExpiredOrIncompatible,
    ]

    private typealias KeyEntry = (fingerprint: String, key: CryptoKey)

    /// In the order of the imported text.
    private var publicKeys: [KeyEntry] = []
    private var privateKeys: [KeyEntry] = []

    /// Set when several keys were exported into one armored block. Messages are then encrypted to all keys, and any private
    /// key may decrypt them.
    private var usesAllKeys = false

    private(set) var hasWellFormedPrivateKeys = true

    private(set) var hasPublicKeysOnly = true

    init(publicArmoredKey: String, privateArmoredKey: String) throws {
        let privateBlocks = extractKeysFromArmored(str: privateArmoredKey)

        for block in extractKeysFromArmored(str: publicArmoredKey) {
            let keys = try Self.readKeys(from: block, privateBlocks: privateBlocks)
            self.usesAllKeys = usesAllKeys || keys.count > 1
            self.hasPublicKeysOnly = hasPublicKeysOnly && !keys.contains { $0.isPrivate() }
            for key in keys {
                Self.add(key, to: &publicKeys)
            }
        }

        for block in privateBlocks {
            let keys = try Self.readKeys(from: block)
            self.usesAllKeys = usesAllKeys || keys.count > 1
            for key in keys where key.isPrivate() {
                Self.add(key, to: &privateKeys)
            }
        }
        self.hasWellFormedPrivateKeys = privateArmoredKey.trimmed.isEmpty
            || (Self.hasOnlyCompleteBlocks(privateArmoredKey) && !privateKeys.isEmpty)
    }

    private static func add(_ key: CryptoKey, to entries: inout [KeyEntry]) {
        let fingerprint = key.getFingerprint().lowercased()
        if let index = entries.firstIndex(where: { $0.fingerprint == fingerprint }) {
            entries[index].key = key
        } else {
            entries.append((fingerprint, key))
        }
    }

    /// Reads a block GopenPGP rejects as a whole key by key. Fails unless all of them are readable.
    private static func readKeys(from block: String, privateBlocks: [String] = []) throws -> [CryptoKey] {
        if let key = CryptoNewKeyFromArmored(block, nil) {
            return [key]
        }
        guard let keys = TransferableKey.read(fromArmored: block) else {
            throw AppError.keyImport
        }
        return try keys.map { key in
            guard let cryptoKey = readKey(key) ?? readPublicKey(key, from: privateBlocks) else {
                throw AppError.pgpKeyNotSupported
            }
            return cryptoKey
        }
    }

    private static func readKey(_ key: TransferableKey) -> CryptoKey? {
        CryptoNewKey(key.replacingCardStubs.data.mutable as Data, nil)
    }

    /// Key servers strip unverified user IDs, but GopenPGP requires one. The private key still has it.
    private static func readPublicKey(_ key: TransferableKey, from privateBlocks: [String]) -> CryptoKey? {
        guard !key.hasUserID else {
            return nil
        }
        return privateBlocks.lazy
            .flatMap { TransferableKey.read(fromArmored: $0) ?? [] }
            .first(where: key.isPublicPart)
            .flatMap(readKey)
            .flatMap { try? $0.toPublic() }
    }

    /// Whether every BEGIN line is followed by its END line, e.g. not lost from the end of a paste.
    private static func hasOnlyCompleteBlocks(_ armoredKey: String) -> Bool {
        let isBegin = armoredKey.splitByNewline()
            .map { $0.trimmed.uppercased() }
            .filter { $0.hasPrefix("-----BEGIN PGP") || $0.hasPrefix("-----END PGP") }
            .map { $0.hasPrefix("-----BEGIN PGP") }
        return isBegin.count.isMultiple(of: 2) && isBegin.enumerated().allSatisfy { $0.element == $0.offset.isMultiple(of: 2) }
    }

    func extractKeysFromArmored(str: String) -> [String] {
        var keys: [String] = []
        var key = ""
        for line in str.splitByNewline() {
            if line.trimmed.uppercased().hasPrefix("-----BEGIN PGP") {
                key = ""
                key += line
            } else if line.trimmed.uppercased().hasPrefix("-----END PGP") {
                key += line
                keys.append(key)
            } else {
                key += line
            }
            key += "\n"
        }
        return keys
    }

    func containsPublicKey(with keyID: String) -> Bool {
        Self.firstKey(in: publicKeys, matching: keyID) != nil
    }

    func containsPrivateKey(with keyID: String) -> Bool {
        Self.firstKey(in: privateKeys, matching: keyID) != nil
    }

    func decrypt(encryptedData: Data, keyID: String?, passphrase: String) throws -> Data? {
        let keys = decryptionKeys(for: keyID)
        guard !keys.isEmpty else {
            throw AppError.decryption
        }

        do {
            let (keyRing, unlockError) = try unlock(keys, passphrase: passphrase)
            do {
                return try keyRing.decrypt(createPGPMessage(from: encryptedData), verifyKey: nil, verifyTime: 0).data
            } catch {
                let isForOtherKey = Self.errorMapping[error.localizedDescription] as? AppError == .keyExpiredOrIncompatible
                throw isForOtherKey ? unlockError ?? error : error
            }
        } catch {
            throw Self.errorMapping[error.localizedDescription, default: error]
        }
    }

    /// Returns the keys the passphrase unlocks, and the error of a key it does not unlock. Throws if it unlocks none.
    private func unlock(_ keys: [CryptoKey], passphrase: String) throws -> (keyRing: CryptoKeyRing, unlockError: Error?) {
        var unlockedKeys: [CryptoKey] = []
        var unlockError: Error?
        for key in keys {
            do {
                var isLocked: ObjCBool = false
                try key.isLocked(&isLocked)
                try unlockedKeys.append(isLocked.boolValue ? key.unlock(passphrase.data(using: .utf8)) : key)
            } catch {
                unlockError = error
            }
        }
        if unlockedKeys.isEmpty, let unlockError {
            throw unlockError
        }
        return try (makeKeyRing(unlockedKeys, orThrow: .decryption), unlockError)
    }

    func encrypt(plainData: Data, keyID: String?, armored: Bool) throws -> Data {
        let keys = encryptionKeys(for: keyID)
        guard !keys.isEmpty else {
            throw AppError.encryption
        }

        let keyRing = try makeKeyRing(keys, orThrow: .encryption)
        let encryptedData = try keyRing.encrypt(CryptoNewPlainMessage(plainData.mutable as Data), privateKey: nil)
        if armored {
            var error: NSError?
            let armor = encryptedData.getArmored(&error)
            guard error == nil else {
                throw error!
            }
            return armor.data(using: .ascii)!
        }
        return encryptedData.getBinary()!
    }

    /// Without a key ID, the first imported key is used.
    private func encryptionKeys(for keyID: String?) -> [CryptoKey] {
        if usesAllKeys {
            return publicKeys.map(\.key)
        }
        guard let keyID else {
            return publicKeys.prefix(1).map(\.key)
        }
        return Self.firstKey(in: publicKeys, matching: keyID).map { [$0] } ?? []
    }

    /// Without a key ID, any key may match: the message may have been encrypted to another key than the first one.
    private func decryptionKeys(for keyID: String?) -> [CryptoKey] {
        guard let keyID, !usesAllKeys else {
            return privateKeys.map(\.key)
        }
        return Self.firstKey(in: privateKeys, matching: keyID).map { [$0] } ?? []
    }

    private static func firstKey(in entries: [KeyEntry], matching keyID: String) -> CryptoKey? {
        entries.first { $0.fingerprint.hasSuffix(keyID.lowercased()) }?.key
    }

    private func makeKeyRing(_ keys: [CryptoKey], orThrow appError: AppError) throws -> CryptoKeyRing {
        var error: NSError?
        guard let keyRing = CryptoNewKeyRing(nil, &error) else {
            throw error as Error? ?? appError
        }
        for key in keys {
            try keyRing.add(key)
        }
        return keyRing
    }

    var keyID: [String] {
        publicKeys.map { $0.fingerprint.uppercased() }
    }

    var shortKeyID: [String] {
        publicKeys.map { $0.fingerprint.suffix(8).uppercased() }
    }
}

/// Accepts armored and binary messages: the armor setting may have changed since the message was encrypted.
func createPGPMessage(from encryptedData: Data) -> CryptoPGPMessage? {
    var error: NSError?
    let message = CryptoNewPGPMessageFromArmored(String(data: encryptedData, encoding: .ascii), &error)
    if error == nil {
        return message
    }
    return CryptoNewPGPMessage(encryptedData.mutable as Data)
}
