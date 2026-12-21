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

    private var publicKeys: [String: CryptoKey] = [:]
    private var privateKeys: [String: CryptoKey] = [:]

    /// Set when several keys were exported into one armored block. Messages are then encrypted to all keys, and any private
    /// key may decrypt them.
    private var usesAllKeys = false

    init(publicArmoredKey: String, privateArmoredKey: String) throws {
        let privateBlocks = extractKeysFromArmored(str: privateArmoredKey)

        for block in extractKeysFromArmored(str: publicArmoredKey) {
            let keys = try Self.readKeys(from: block, privateBlocks: privateBlocks) { $0.canEncrypt() }
            self.usesAllKeys = usesAllKeys || keys.count > 1
            for key in keys {
                publicKeys[key.getFingerprint().lowercased()] = key
            }
        }

        for block in privateBlocks {
            let keys = try Self.readKeys(from: block)
            self.usesAllKeys = usesAllKeys || keys.count > 1
            for key in keys {
                privateKeys[key.getFingerprint().lowercased()] = key
            }
        }
    }

    /// Reads a block GopenPGP rejects as a whole key by key. Fails unless all of them are usable, since the caller then falls
    /// back to ObjectivePGP, which may support them.
    private static func readKeys(from block: String, privateBlocks: [String] = [], isUsable: (CryptoKey) -> Bool = { _ in true }) throws -> [CryptoKey] {
        var error: NSError?
        if let key = CryptoNewKeyFromArmored(block, &error) {
            return [key]
        }
        let readError: Error = error ?? AppError.keyImport
        guard let keys = TransferableKey.read(fromArmored: block) else {
            throw readError
        }
        return try keys.map { key in
            guard let cryptoKey = readKey(key) ?? readPublicKey(key, from: privateBlocks), isUsable(cryptoKey) else {
                throw readError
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
        publicKeys.keys.contains { key in key.hasSuffix(keyID.lowercased()) }
    }

    func containsPrivateKey(with keyID: String) -> Bool {
        privateKeys.keys.contains { key in key.hasSuffix(keyID.lowercased()) }
    }

    func decrypt(encryptedData: Data, keyID: String?, passphrase: String) throws -> Data? {
        let keys = selectKeys(from: privateKeys, keyID: keyID)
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
        let keys = selectKeys(from: publicKeys, keyID: keyID)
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

    private func selectKeys(from keys: [String: CryptoKey], keyID: String?) -> [CryptoKey] {
        if usesAllKeys {
            return Array(keys.values)
        }
        if let keyID {
            return keys.first { key, _ in key.hasSuffix(keyID.lowercased()) }.map { [$0.value] } ?? []
        }
        return keys.first.map { [$0.value] } ?? []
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
        publicKeys.keys.map { $0.uppercased() }
    }

    var shortKeyID: [String] {
        publicKeys.keys.map { $0.suffix(8).uppercased() }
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
