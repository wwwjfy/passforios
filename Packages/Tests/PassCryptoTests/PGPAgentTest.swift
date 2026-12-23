//
//  PGPAgentTest.swift
//  PassCryptoTests
//
//  Created by Yishi Lin on 2019/7/17.
//  Copyright © 2019 Bob Sun. All rights reserved.
//

import PassCore
import PassStorage
import PassTestKeys
import PassTestSupport
import XCTest

@testable import PassCrypto

final class PGPAgentTest: XCTestCase {
    private var keychain: InMemoryAppKeychain!
    private var pgpAgent: PGPAgent!
    private var settings: InMemorySettings!

    private let testData = Data("Hello World!".utf8)

    override func setUp() {
        super.setUp()
        keychain = InMemoryAppKeychain()
        settings = InMemorySettings()
        pgpAgent = PGPAgent(keyStore: keychain, settings: settings)
    }

    override func tearDown() {
        keychain.removeAllContent()
        super.tearDown()
    }

    private struct KeyStoreError: Error {}

    /// Fails to store `failingKey`, to read `unreadableKey` and to look up `erroringKey` at all; everything else goes to
    /// `store`.
    private final class FailingKeyStore: KeyStore {
        let store = InMemoryAppKeychain()
        let failingKey: String?
        let unreadableKey: String?
        let erroringKey: String?

        init(failingKey: String? = nil, unreadableKey: String? = nil, erroringKey: String? = nil) {
            self.failingKey = failingKey
            self.unreadableKey = unreadableKey
            self.erroringKey = erroringKey
        }

        func add(string: String?, for key: String) throws {
            guard key != failingKey else {
                throw KeyStoreError()
            }
            store.add(string: string, for: key)
        }

        func contains(key: String) -> Bool { (try? exists(key: key)) ?? false }

        func exists(key: String) throws -> Bool {
            guard key != erroringKey else {
                throw KeyStoreError()
            }
            return store.exists(key: key)
        }

        func get(for key: String) -> String? { [unreadableKey, erroringKey].contains(key) ? nil : store.get(for: key) }
        func removeContent(for key: String) { store.removeContent(for: key) }
        func removeAllContent() { store.removeAllContent() }
        func removeAllContent(withPrefix prefix: String) { store.removeAllContent(withPrefix: prefix) }
    }

    private let armorCombinations = [
        (true, true),
        (true, false),
        (false, true),
        (false, false),
    ]

    private func basicEncryptDecrypt(using pgpAgent: PGPAgent, keyID: String, encryptKeyID: String? = nil, passphraseProvider: PassphraseProvider = TestPassphraseProvider.testKeys, encryptInArmored: Bool = true, decryptFromArmored: Bool = true) async throws -> Data? {
        settings.encryptInArmored = encryptInArmored
        let encryptedData = try await pgpAgent.encrypt(plainData: testData, keyID: keyID)
        settings.encryptInArmored = decryptFromArmored
        return try await pgpAgent.decrypt(encryptedData: encryptedData, keyID: encryptKeyID ?? keyID, passphraseProvider: passphraseProvider)
    }

    private func assertThrowsError(_ body: () async throws -> some Any, check: (Error) -> Void, file: StaticString = #filePath, line: UInt = #line) async {
        do {
            _ = try await body()
            XCTFail("Expected an error", file: file, line: line)
        } catch {
            check(error)
        }
    }

    func testMultiKeys() async throws {
        for testKeyInfo in [RSA2048_RSA4096, ED25519_NISTP384] {
            keychain.removeAllContent()
            try importKeys(testKeyInfo.publicKeys, testKeyInfo.privateKeys)
            XCTAssert(pgpAgent.isPrepared)
            try await pgpAgent.initKeys()
            for (encryptInArmored, decryptFromArmored) in armorCombinations {
                for id in testKeyInfo.fingerprints {
                    let decrypted = try await basicEncryptDecrypt(using: pgpAgent, keyID: id, encryptInArmored: encryptInArmored, decryptFromArmored: decryptFromArmored)
                    XCTAssertEqual(decrypted, testData)
                }
            }
        }
    }

    func testBasicEncryptDecrypt() async throws {
        for testKeyInfo in [
            RSA2048,
            RSA2048_SUB,
            RSA3072_NO_PASSPHRASE,
            RSA4096,
            RSA4096_SUB,
            ED25519,
            ED25519_SUB,
            NISTP384,
        ] {
            keychain.removeAllContent()
            try importKeys(testKeyInfo.publicKey, testKeyInfo.privateKey)
            XCTAssert(pgpAgent.isPrepared)
            try await pgpAgent.initKeys()
            let importedKeyID = try await pgpAgent.getKeyID().first!
            XCTAssert(importedKeyID.lowercased().hasSuffix(testKeyInfo.fingerprint))
            for (encryptInArmored, decryptFromArmored) in armorCombinations {
                let decrypted = try await basicEncryptDecrypt(using: pgpAgent, keyID: testKeyInfo.fingerprint, encryptInArmored: encryptInArmored, decryptFromArmored: decryptFromArmored)
                XCTAssertEqual(decrypted, testData)
            }
        }
    }

    func testNoPrivateKey() async throws {
        try KeyFileManager(keyType: PGPKey.PUBLIC, keyPath: "", keyHandler: keychain.add).importKey(from: RSA2048.publicKey)
        XCTAssertFalse(pgpAgent.isPrepared)
        await assertThrowsError {
            try await pgpAgent.initKeys()
        } check: {
            XCTAssertEqual($0 as! AppError, AppError.keyImport)
        }
        await assertThrowsError {
            try await basicEncryptDecrypt(using: pgpAgent, keyID: RSA2048.fingerprint)
        } check: {
            XCTAssertEqual($0 as! AppError, AppError.keyImport)
        }
    }

    func testInterchangePublicAndPrivateKey() async throws {
        try importKeys(RSA2048.privateKey, RSA2048.publicKey)
        XCTAssert(pgpAgent.isPrepared)
        await assertThrowsError {
            try await basicEncryptDecrypt(using: pgpAgent, keyID: RSA2048.fingerprint)
        } check: {
            XCTAssert($0.localizedDescription.contains("gopenpgp: unable to add locked key to a keyring"))
        }
    }

    func testIncompatibleKeyTypes() async throws {
        try importKeys(ED25519.publicKey, RSA2048.privateKey)
        XCTAssert(pgpAgent.isPrepared)
        await assertThrowsError {
            try await basicEncryptDecrypt(using: pgpAgent, keyID: ED25519.fingerprint, encryptKeyID: RSA2048.fingerprint)
        } check: {
            XCTAssertEqual($0 as! AppError, AppError.keyExpiredOrIncompatible)
        }
    }

    func testCorruptedKey() async throws {
        try importKeys(RSA2048.publicKey.replacingOccurrences(of: "1", with: ""), RSA2048.privateKey)
        XCTAssert(pgpAgent.isPrepared)
        await assertThrowsError {
            try await basicEncryptDecrypt(using: pgpAgent, keyID: RSA2048.fingerprint)
        } check: {
            XCTAssertEqual($0 as? AppError, .keyImport)
        }
    }

    func testEmptyArmoredKey() async throws {
        try importKeys(
            "-----BEGIN PGP PUBLIC KEY BLOCK-----\n\n-----END PGP PUBLIC KEY BLOCK-----\n",
            "-----BEGIN PGP PRIVATE KEY BLOCK-----\n\n-----END PGP PRIVATE KEY BLOCK-----\n"
        )
        XCTAssert(pgpAgent.isPrepared)
        await assertThrowsError {
            try await pgpAgent.initKeys()
        } check: {
            XCTAssertEqual($0 as! AppError, AppError.keyImport)
        }
        await assertThrowsError {
            try await pgpAgent.getShortKeyID()
        } check: {
            XCTAssertEqual($0 as! AppError, AppError.keyImport)
        }
        await assertThrowsError {
            try await basicEncryptDecrypt(using: pgpAgent, keyID: RSA2048.fingerprint)
        } check: {
            XCTAssertEqual($0 as! AppError, AppError.keyImport)
        }
    }

    func testTruncatedKey() async throws {
        try importKeys(
            String(RSA2048.publicKey.prefix(300)) + "\n-----END PGP PUBLIC KEY BLOCK-----\n",
            String(RSA2048.privateKey.prefix(300)) + "\n-----END PGP PRIVATE KEY BLOCK-----\n"
        )
        XCTAssert(pgpAgent.isPrepared)
        await assertThrowsError {
            try await pgpAgent.getShortKeyID()
        } check: {
            XCTAssertEqual($0 as? AppError, .keyImport)
        }
    }

    func testUnsupportedStoredKeyIsReportedAndKept() async throws {
        let key = RIPEMD160_SIGNED
        try importKeys(key.publicKey, key.privateKey)
        let provider = TestPassphraseProvider { _ in key.passphrase }

        await assertThrowsError {
            try await pgpAgent.initKeys()
        } check: {
            XCTAssertEqual($0 as? AppError, .pgpKeyNotSupported)
        }
        await assertThrowsError {
            try await pgpAgent.encrypt(plainData: testData)
        } check: {
            XCTAssertEqual($0 as? AppError, .pgpKeyNotSupported)
        }
        await assertThrowsError {
            try await pgpAgent.decrypt(encryptedData: testData, passphraseProvider: provider)
        } check: {
            XCTAssertEqual($0 as? AppError, .pgpKeyNotSupported)
        }

        XCTAssertEqual(provider.requests, [])
        XCTAssertEqual(keychain.get(for: PGPKey.PUBLIC.getKeychainKey()), key.publicKey)
        XCTAssertEqual(keychain.get(for: PGPKey.PRIVATE.getKeychainKey()), key.privateKey)
    }

    func testImportKeysStoresKeysAndForgetsPassphrases() async throws {
        try importKeys(RSA2048.publicKey, RSA2048.privateKey)
        let oldPassphraseKey = AppKeychain.getPGPKeyPassphraseKey(keyID: RSA2048.fingerprint)
        keychain.add(string: RSA2048.passphrase, for: oldPassphraseKey)

        try await pgpAgent.importKeys(publicArmoredKey: ED25519.publicKey, privateArmoredKey: ED25519.privateKey)

        XCTAssertEqual(keychain.get(for: PGPKey.PUBLIC.getKeychainKey()), ED25519.publicKey)
        XCTAssertEqual(keychain.get(for: PGPKey.PRIVATE.getKeychainKey()), ED25519.privateKey)
        XCTAssertNil(keychain.get(for: oldPassphraseKey))
        let shortKeyIDs = try await pgpAgent.getShortKeyID()
        XCTAssertEqual(shortKeyIDs, [ED25519.fingerprint.uppercased()])
        let decrypted = try await basicEncryptDecrypt(using: pgpAgent, keyID: ED25519.fingerprint)
        XCTAssertEqual(decrypted, testData)
    }

    func testImportUnreadableKeysKeepsStoredKeysAndPassphrases() async throws {
        try importKeys(RSA2048.publicKey, RSA2048.privateKey)
        let keyIDs = try await pgpAgent.getKeyID()
        let passphraseKey = try AppKeychain.getPGPKeyPassphraseKey(keyID: XCTUnwrap(keyIDs.first))
        keychain.add(string: RSA2048.passphrase, for: passphraseKey)
        struct UnreadablePair {
            let publicKey: String
            let privateKey: String
            let error: AppError
        }
        let unreadablePairs: [UnreadablePair] = [
            UnreadablePair(publicKey: RIPEMD160_SIGNED.publicKey, privateKey: RIPEMD160_SIGNED.privateKey, error: .pgpKeyNotSupported),
            UnreadablePair(publicKey: ED25519.publicKey, privateKey: RIPEMD160_SIGNED.privateKey, error: .pgpKeyNotSupported),
            UnreadablePair(publicKey: ED25519.publicKey.replacingOccurrences(of: "1", with: ""), privateKey: ED25519.privateKey, error: .keyImport),
            UnreadablePair(publicKey: ED25519.publicKey, privateKey: String(ED25519.privateKey.prefix(300)) + "\n-----END PGP PRIVATE KEY BLOCK-----\n", error: .keyImport),
            UnreadablePair(publicKey: "not a key", privateKey: ED25519.privateKey, error: .keyImport),
            UnreadablePair(publicKey: ED25519.publicKey, privateKey: ED25519.privateKey.replacingOccurrences(of: "-----END PGP PRIVATE KEY BLOCK-----", with: ""), error: .keyImport),
            UnreadablePair(publicKey: ED25519.publicKey, privateKey: ED25519.privateKey + "\n" + ED25519.privateKey.prefix(300), error: .keyImport),
            UnreadablePair(publicKey: ED25519.publicKey, privateKey: "not a key", error: .keyImport),
            UnreadablePair(publicKey: ED25519.privateKey, privateKey: ED25519.publicKey, error: .keyImport),
            UnreadablePair(publicKey: ED25519.publicKey, privateKey: ED25519.publicKey, error: .keyImport),
            UnreadablePair(publicKey: "", privateKey: "", error: .keyImport),
            UnreadablePair(publicKey: ED25519.publicKey + "≠", privateKey: ED25519.privateKey, error: .encoding),
        ]

        for pair in unreadablePairs {
            await assertThrowsError {
                try await pgpAgent.importKeys(publicArmoredKey: pair.publicKey, privateArmoredKey: pair.privateKey)
            } check: {
                XCTAssertEqual($0 as? AppError, pair.error)
            }
        }

        XCTAssertEqual(keychain.get(for: PGPKey.PUBLIC.getKeychainKey()), RSA2048.publicKey)
        XCTAssertEqual(keychain.get(for: PGPKey.PRIVATE.getKeychainKey()), RSA2048.privateKey)
        XCTAssertEqual(keychain.get(for: passphraseKey), RSA2048.passphrase)
        let provider = TestPassphraseProvider { _ in nil }
        let decrypted = try await basicEncryptDecrypt(using: pgpAgent, keyID: XCTUnwrap(keyIDs.first), passphraseProvider: provider)
        XCTAssertEqual(decrypted, testData)
        XCTAssertEqual(provider.requests, [])
    }

    func testImportKeysKeepsStoredPairWhenPrivateKeyCannotBeStored() async {
        let keyStore = FailingKeyStore(failingKey: PGPKey.PRIVATE.getKeychainKey())
        let passphraseKey = AppKeychain.getPGPKeyPassphraseKey(keyID: RSA2048.fingerprint)
        keyStore.store.add(string: RSA2048.publicKey, for: PGPKey.PUBLIC.getKeychainKey())
        keyStore.store.add(string: RSA2048.privateKey, for: PGPKey.PRIVATE.getKeychainKey())
        keyStore.store.add(string: RSA2048.passphrase, for: passphraseKey)
        let pgpAgent = PGPAgent(keyStore: keyStore, settings: settings)

        await assertThrowsError {
            try await pgpAgent.importKeys(publicArmoredKey: ED25519.publicKey, privateArmoredKey: ED25519.privateKey)
        } check: {
            XCTAssert($0 is KeyStoreError)
        }

        XCTAssertEqual(keyStore.get(for: PGPKey.PUBLIC.getKeychainKey()), RSA2048.publicKey)
        XCTAssertEqual(keyStore.get(for: PGPKey.PRIVATE.getKeychainKey()), RSA2048.privateKey)
        XCTAssertEqual(keyStore.get(for: passphraseKey), RSA2048.passphrase)
    }

    func testImportKeysKeepsUnreadablePublicKeyItemWhenPrivateKeyCannotBeStored() async {
        let keyStore = FailingKeyStore(failingKey: PGPKey.PRIVATE.getKeychainKey(), unreadableKey: PGPKey.PUBLIC.getKeychainKey())
        keyStore.store.add(string: RSA2048.publicKey, for: PGPKey.PUBLIC.getKeychainKey())
        keyStore.store.add(string: RSA2048.privateKey, for: PGPKey.PRIVATE.getKeychainKey())
        let pgpAgent = PGPAgent(keyStore: keyStore, settings: settings)

        await assertThrowsError {
            try await pgpAgent.importKeys(publicArmoredKey: ED25519.publicKey, privateArmoredKey: ED25519.privateKey)
        } check: {
            XCTAssert($0 is KeyStoreError)
        }

        XCTAssertEqual(keyStore.store.get(for: PGPKey.PUBLIC.getKeychainKey()), ED25519.publicKey)
        XCTAssertEqual(keyStore.store.get(for: PGPKey.PRIVATE.getKeychainKey()), RSA2048.privateKey)
    }

    func testImportKeysDoesNotDeleteThePublicKeyItemWhenLookingItUpFailsAndPrivateKeyCannotBeStored() async {
        let keyStore = FailingKeyStore(failingKey: PGPKey.PRIVATE.getKeychainKey(), erroringKey: PGPKey.PUBLIC.getKeychainKey())
        keyStore.store.add(string: RSA2048.publicKey, for: PGPKey.PUBLIC.getKeychainKey())
        keyStore.store.add(string: RSA2048.privateKey, for: PGPKey.PRIVATE.getKeychainKey())
        let pgpAgent = PGPAgent(keyStore: keyStore, settings: settings)

        await assertThrowsError {
            try await pgpAgent.importKeys(publicArmoredKey: ED25519.publicKey, privateArmoredKey: ED25519.privateKey)
        } check: {
            XCTAssert($0 is KeyStoreError)
        }

        XCTAssertEqual(keyStore.store.get(for: PGPKey.PUBLIC.getKeychainKey()), ED25519.publicKey)
        XCTAssertEqual(keyStore.store.get(for: PGPKey.PRIVATE.getKeychainKey()), RSA2048.privateKey)
    }

    func testImportKeysRemovesNewPublicKeyWhenNoneWasStoredAndPrivateKeyCannotBeStored() async {
        let keyStore = FailingKeyStore(failingKey: PGPKey.PRIVATE.getKeychainKey())
        let pgpAgent = PGPAgent(keyStore: keyStore, settings: settings)

        await assertThrowsError {
            try await pgpAgent.importKeys(publicArmoredKey: ED25519.publicKey, privateArmoredKey: ED25519.privateKey)
        } check: {
            XCTAssert($0 is KeyStoreError)
        }

        XCTAssertFalse(keyStore.contains(key: PGPKey.PUBLIC.getKeychainKey()))
    }

    func testImportKeysWithEmptyPrivateKey() async throws {
        try importKeys(RSA2048.publicKey, RSA2048.privateKey)

        try await pgpAgent.importKeys(publicArmoredKey: ED25519.publicKey, privateArmoredKey: "")

        XCTAssertEqual(keychain.get(for: PGPKey.PUBLIC.getKeychainKey()), ED25519.publicKey)
        XCTAssertEqual(keychain.get(for: PGPKey.PRIVATE.getKeychainKey()), "")
        XCTAssert(pgpAgent.isPrepared)
        let encrypted = try await pgpAgent.encrypt(plainData: testData, keyID: ED25519.fingerprint)
        XCTAssertFalse(encrypted.isEmpty)
    }

    func testImportKeysWithCardStubPrivateKey() async throws {
        try await pgpAgent.importKeys(publicArmoredKey: CARD_STUB.publicKey, privateArmoredKey: CARD_STUB.privateKey)

        XCTAssertEqual(keychain.get(for: PGPKey.PRIVATE.getKeychainKey()), CARD_STUB.privateKey)
    }

    func testImportKeysWithPublicBlockBeforePrivateKey() async throws {
        let privateText = ED25519.publicKey + "\n" + ED25519.privateKey

        try await pgpAgent.importKeys(publicArmoredKey: ED25519.publicKey, privateArmoredKey: privateText)

        let decrypted = try await basicEncryptDecrypt(using: pgpAgent, keyID: ED25519.fingerprint)
        XCTAssertEqual(decrypted, testData)
    }

    func testImportKeysWithOtherPublicKeysInPrivateText() async throws {
        let privateTexts = [
            ED25519.privateKey + "\n" + RSA2048.publicKey,
            ED25519.privateKey + "\n" + ED25519.publicKey,
        ]

        for privateText in privateTexts {
            try await pgpAgent.importKeys(publicArmoredKey: ED25519.publicKey, privateArmoredKey: privateText)

            XCTAssertEqual(keychain.get(for: PGPKey.PRIVATE.getKeychainKey()), privateText)
            let decrypted = try await basicEncryptDecrypt(using: pgpAgent, keyID: ED25519.fingerprint)
            XCTAssertEqual(decrypted, testData)
        }
    }

    func testImportKeysRejectsPrivateKeyInPublicText() async {
        let key = RSA3072_NO_PASSPHRASE
        let publicTexts = [
            key.privateKey,
            key.publicKey + "\n" + key.privateKey,
        ]

        for publicText in publicTexts {
            await assertThrowsError {
                try await pgpAgent.importKeys(publicArmoredKey: publicText, privateArmoredKey: key.privateKey)
            } check: {
                XCTAssertEqual($0 as? AppError, .keyImport)
            }
            await assertThrowsError {
                try await pgpAgent.importKeys(publicArmoredKey: publicText, privateArmoredKey: nil)
            } check: {
                XCTAssertEqual($0 as? AppError, .keyImport)
            }
        }

        XCTAssertFalse(keychain.contains(key: PGPKey.PUBLIC.getKeychainKey()))
        XCTAssertFalse(keychain.contains(key: PGPKey.PRIVATE.getKeychainKey()))
    }

    func testImportPublicKeyOnlyDoesNotRecheckStoredPrivateText() async throws {
        let storedPrivateText = ED25519.privateKey + "\n" + ED25519.privateKey.prefix(300)
        try importKeys(RSA2048.publicKey, storedPrivateText)

        try await pgpAgent.importKeys(publicArmoredKey: ED25519.publicKey, privateArmoredKey: nil)

        XCTAssertEqual(keychain.get(for: PGPKey.PUBLIC.getKeychainKey()), ED25519.publicKey)
        XCTAssertEqual(keychain.get(for: PGPKey.PRIVATE.getKeychainKey()), storedPrivateText)
        let decrypted = try await basicEncryptDecrypt(using: pgpAgent, keyID: ED25519.fingerprint)
        XCTAssertEqual(decrypted, testData)
    }

    func testImportKeysWithoutPrivateKeyKeepsStoredPrivateKey() async throws {
        try importKeys(ED25519.publicKey, ED25519.privateKey)

        try await pgpAgent.importKeys(publicArmoredKey: ED25519.publicKey, privateArmoredKey: nil)

        XCTAssertEqual(keychain.get(for: PGPKey.PRIVATE.getKeychainKey()), ED25519.privateKey)
        let decrypted = try await basicEncryptDecrypt(using: pgpAgent, keyID: ED25519.fingerprint)
        XCTAssertEqual(decrypted, testData)
    }

    func testImportKeysWithoutPrivateKeyNeverWritesTheStoredPrivateKey() async throws {
        let privateKey = PGPKey.PRIVATE.getKeychainKey()
        let keyStores = [
            FailingKeyStore(failingKey: privateKey),
            FailingKeyStore(unreadableKey: privateKey),
            FailingKeyStore(erroringKey: privateKey),
        ]

        for keyStore in keyStores {
            keyStore.store.add(string: RSA2048.publicKey, for: PGPKey.PUBLIC.getKeychainKey())
            keyStore.store.add(string: RSA2048.privateKey, for: privateKey)
            let pgpAgent = PGPAgent(keyStore: keyStore, settings: settings)

            try await pgpAgent.importKeys(publicArmoredKey: ED25519.publicKey, privateArmoredKey: nil)

            XCTAssertEqual(keyStore.store.get(for: PGPKey.PUBLIC.getKeychainKey()), ED25519.publicKey)
            XCTAssertEqual(keyStore.store.get(for: privateKey), RSA2048.privateKey)
        }
    }

    func testImportKeysWithoutAnyPrivateKeyStoresEmptyPrivateKey() async throws {
        try await pgpAgent.importKeys(publicArmoredKey: ED25519.publicKey, privateArmoredKey: nil)

        XCTAssertEqual(keychain.get(for: PGPKey.PRIVATE.getKeychainKey()), "")
        XCTAssert(pgpAgent.isPrepared)
    }

    func testUnsetKeys() async throws {
        try importKeys(ED25519.publicKey, ED25519.privateKey)
        XCTAssert(pgpAgent.isPrepared)
        let decrypted = try await basicEncryptDecrypt(using: pgpAgent, keyID: ED25519.fingerprint)
        XCTAssertEqual(decrypted, testData)
        keychain.removeContent(for: PGPKey.PUBLIC.getKeychainKey())
        keychain.removeContent(for: PGPKey.PRIVATE.getKeychainKey())
        await assertThrowsError {
            try await basicEncryptDecrypt(using: pgpAgent, keyID: ED25519.fingerprint)
        } check: {
            XCTAssertEqual($0 as! AppError, AppError.keyImport)
        }
    }

    func testNoDecryptionWithIncorrectPassphrase() async throws {
        try importKeys(RSA2048.publicKey, RSA2048.privateKey)

        let correctPassphrase = TestPassphraseProvider { _ in requestPGPKeyPassphrase(keyID: RSA2048.fingerprint) }
        let incorrectPassphrase = TestPassphraseProvider { _ in "incorrect passphrase" }

        // Provide the correct passphrase.
        let decrypted = try await basicEncryptDecrypt(using: pgpAgent, keyID: RSA2048.fingerprint, passphraseProvider: correctPassphrase)
        XCTAssertEqual(decrypted, testData)
        XCTAssertEqual(correctPassphrase.requests.count, 1)

        // Provide the wrong passphrase.
        await assertThrowsError {
            try await basicEncryptDecrypt(using: pgpAgent, keyID: RSA2048.fingerprint, passphraseProvider: incorrectPassphrase)
        } check: {
            XCTAssertEqual($0 as! AppError, AppError.wrongPassphrase)
        }
        XCTAssertEqual(incorrectPassphrase.requests.count, 1)

        // Ask for the passphrase because the previous decryption has failed.
        let decryptedAgain = try await basicEncryptDecrypt(using: pgpAgent, keyID: RSA2048.fingerprint, passphraseProvider: correctPassphrase)
        XCTAssertEqual(decryptedAgain, testData)
        XCTAssertEqual(correctPassphrase.requests.count, 2)
    }

    func testStoredPassphraseIsUsedWithoutAsking() async throws {
        try importKeys(RSA2048.publicKey, RSA2048.privateKey)
        let keyIDs = try await pgpAgent.getKeyID()
        let keyID = try XCTUnwrap(keyIDs.first)
        keychain.add(string: requestPGPKeyPassphrase(keyID: RSA2048.fingerprint), for: AppKeychain.getPGPKeyPassphraseKey(keyID: keyID))
        let provider = TestPassphraseProvider { _ in nil }

        let decrypted = try await basicEncryptDecrypt(using: pgpAgent, keyID: keyID, passphraseProvider: provider)

        XCTAssertEqual(decrypted, testData)
        XCTAssertEqual(provider.requests, [])
    }

    func testPassphraseStoredForLongKeyIDIsUsed() async throws {
        try importKeys(RSA2048.publicKey, RSA2048.privateKey)
        let keyIDs = try await pgpAgent.getKeyID()
        let keyID = try XCTUnwrap(keyIDs.first)
        keychain.add(string: RSA2048.passphrase, for: AppKeychain.getPGPKeyPassphraseKey(keyID: String(keyID.suffix(16))))
        let provider = TestPassphraseProvider { _ in nil }

        let decrypted = try await basicEncryptDecrypt(using: pgpAgent, keyID: keyID, passphraseProvider: provider)

        XCTAssertEqual(decrypted, testData)
        XCTAssertEqual(provider.requests, [])
    }

    func testUnansweredPassphraseRequestCancelsAndKeepsStoredPassphrase() async throws {
        try importKeys(RSA2048.publicKey, RSA2048.privateKey)
        let keyIDs = try await pgpAgent.getKeyID()
        let keyID = try XCTUnwrap(keyIDs.first)
        let passphraseKey = AppKeychain.getPGPKeyPassphraseKey(keyID: keyID)
        let correctPassphrase = requestPGPKeyPassphrase(keyID: RSA2048.fingerprint)
        settings.isRememberPGPPassphraseOn = true
        keychain.add(string: "incorrect passphrase", for: passphraseKey)
        await assertThrowsError {
            try await basicEncryptDecrypt(using: pgpAgent, keyID: keyID)
        } check: {
            XCTAssertEqual($0 as? AppError, .wrongPassphrase)
        }
        keychain.add(string: correctPassphrase, for: passphraseKey)
        let noAnswer = TestPassphraseProvider { _ in nil }

        await assertThrowsError {
            try await basicEncryptDecrypt(using: pgpAgent, keyID: keyID, passphraseProvider: noAnswer)
        } check: {
            XCTAssert($0 is CancellationError)
        }

        XCTAssertEqual(noAnswer.requests.count, 1)
        XCTAssertEqual(keychain.get(for: passphraseKey), correctPassphrase)
    }

    func testAskedPassphraseIsPrefilledAndRememberedWhenEnabled() async throws {
        try importKeys(RSA2048.publicKey, RSA2048.privateKey)
        let keyIDs = try await pgpAgent.getKeyID()
        let keyID = try XCTUnwrap(keyIDs.first)
        let passphraseKey = AppKeychain.getPGPKeyPassphraseKey(keyID: keyID)
        let incorrectPassphrase = TestPassphraseProvider { _ in "incorrect passphrase" }
        let correctPassphrase = TestPassphraseProvider { _ in requestPGPKeyPassphrase(keyID: RSA2048.fingerprint) }

        settings.isRememberPGPPassphraseOn = false
        await assertThrowsError {
            try await basicEncryptDecrypt(using: pgpAgent, keyID: keyID, passphraseProvider: incorrectPassphrase)
        } check: {
            XCTAssertEqual($0 as! AppError, AppError.wrongPassphrase)
        }
        XCTAssertEqual(incorrectPassphrase.requests, [TestPassphraseProvider.Request(request: .pgpKey(keyID: keyID), prefill: nil)])
        XCTAssertNil(keychain.get(for: passphraseKey))

        settings.isRememberPGPPassphraseOn = true
        keychain.add(string: "stale passphrase", for: passphraseKey)
        let decrypted = try await basicEncryptDecrypt(using: pgpAgent, keyID: keyID, passphraseProvider: correctPassphrase)

        XCTAssertEqual(decrypted, testData)
        XCTAssertEqual(correctPassphrase.requests, [TestPassphraseProvider.Request(request: .pgpKey(keyID: keyID), prefill: "stale passphrase")])
        XCTAssertEqual(keychain.get(for: passphraseKey), requestPGPKeyPassphrase(keyID: RSA2048.fingerprint))
    }

    func testConcurrentAccess() async throws {
        try importKeys(ED25519.publicKey, ED25519.privateKey)
        let encryptedData = try await pgpAgent.encrypt(plainData: testData, keyID: ED25519.fingerprint)
        let pgpAgent = pgpAgent!
        let testData = testData
        let provider = TestPassphraseProvider.testKeys

        await withTaskGroup(of: Void.self) { group in
            for iteration in 0 ..< 400 {
                group.addTask {
                    switch iteration % 8 {
                    case 0:
                        let decrypted = try? await pgpAgent.decrypt(encryptedData: encryptedData, keyID: ED25519.fingerprint, passphraseProvider: provider)
                        XCTAssertEqual(decrypted, testData)
                    case 1:
                        let decrypted = try? await pgpAgent.decrypt(encryptedData: encryptedData, passphraseProvider: provider)
                        XCTAssertEqual(decrypted, testData)
                    case 2:
                        let encrypted = try? await pgpAgent.encrypt(plainData: testData, keyID: ED25519.fingerprint)
                        XCTAssertNotNil(encrypted)
                    case 3, 4, 5:
                        let keyIDs = try? await pgpAgent.getShortKeyID()
                        XCTAssertFalse(keyIDs?.isEmpty ?? true)
                    default:
                        await pgpAgent.uninitKeys()
                        _ = await pgpAgent.isInitialized
                    }
                }
            }
        }

        let decrypted = try await basicEncryptDecrypt(using: pgpAgent, keyID: ED25519.fingerprint)
        XCTAssertEqual(decrypted, testData)
    }

    private func importKeys(_ publicKey: String, _ privateKey: String) throws {
        try KeyFileManager(keyType: PGPKey.PUBLIC, keyPath: "", keyHandler: keychain.add).importKey(from: publicKey)
        try KeyFileManager(keyType: PGPKey.PRIVATE, keyPath: "", keyHandler: keychain.add).importKey(from: privateKey)
    }
}
