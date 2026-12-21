//
//  PGPInterfaceTest.swift
//  PassCryptoTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassTestKeys
import XCTest

@testable import PassCrypto

final class PGPInterfaceTest: XCTestCase {
    private let plainData = Data("Hello World!".utf8)

    func testMakePGPInterfaceRejectsMalformedKeys() {
        let malformed = "-----BEGIN PGP PUBLIC KEY BLOCK-----\n\nbm8ga2V5\n-----END PGP PUBLIC KEY BLOCK-----"

        XCTAssertThrowsError(try makePGPInterface(publicArmoredKey: malformed, privateArmoredKey: malformed)) { error in
            XCTAssertEqual(error as? AppError, .keyImport)
        }
    }

    func testGopenPGPRoundTrip() throws {
        let interface = try GopenPGPInterface(publicArmoredKey: RSA2048.publicKey, privateArmoredKey: RSA2048.privateKey)

        try assertRoundTrip(interface, keyID: RSA2048.fingerprint, passphrase: RSA2048.passphrase)
    }

    func testGopenPGPKeyIDs() throws {
        let interface = try GopenPGPInterface(publicArmoredKey: RSA2048_RSA4096.publicKeys, privateArmoredKey: RSA2048_RSA4096.privateKeys)

        XCTAssertEqual(Set(interface.shortKeyID), Set(RSA2048_RSA4096.fingerprints.map { $0.uppercased() }))
        XCTAssertEqual(interface.keyID.count, 2)
        for fingerprint in RSA2048_RSA4096.fingerprints {
            XCTAssertTrue(interface.containsPublicKey(with: fingerprint))
            XCTAssertTrue(interface.containsPrivateKey(with: fingerprint.uppercased()))
        }
        XCTAssertFalse(interface.containsPublicKey(with: ED25519.fingerprint))
    }

    func testGopenPGPWrongPassphrase() throws {
        let interface = try GopenPGPInterface(publicArmoredKey: RSA2048.publicKey, privateArmoredKey: RSA2048.privateKey)
        let encrypted = try interface.encrypt(plainData: plainData, keyID: nil, armored: false)

        XCTAssertThrowsError(try interface.decrypt(encryptedData: encrypted, keyID: nil, passphrase: "wrong")) { error in
            XCTAssertEqual(error as? AppError, .wrongPassphrase)
        }
    }

    func testGopenPGPUnknownKeyIDFails() throws {
        let interface = try GopenPGPInterface(publicArmoredKey: RSA2048.publicKey, privateArmoredKey: RSA2048.privateKey)

        XCTAssertThrowsError(try interface.encrypt(plainData: plainData, keyID: ED25519.fingerprint, armored: false)) { error in
            XCTAssertEqual(error as? AppError, .encryption)
        }
        XCTAssertThrowsError(try interface.decrypt(encryptedData: Data(), keyID: ED25519.fingerprint, passphrase: "")) { error in
            XCTAssertEqual(error as? AppError, .decryption)
        }
    }

    func testEncryptsToFirstPublicKeyWithoutKeyID() throws {
        for (first, second) in [(ED25519, NISTP384), (NISTP384, ED25519)] {
            for _ in 0 ..< 10 {
                let interface = try makeInterface(publicKeys: [first, second], privateKeys: [second, first])
                XCTAssertEqual(interface.shortKeyID, [first, second].map { $0.fingerprint.uppercased() })

                let encrypted = try interface.encrypt(plainData: plainData, keyID: nil, armored: false)

                XCTAssertEqual(try makeInterface(first).decrypt(encryptedData: encrypted, keyID: nil, passphrase: first.passphrase), plainData)
                XCTAssertThrowsError(try makeInterface(second).decrypt(encryptedData: encrypted, keyID: nil, passphrase: second.passphrase)) { error in
                    XCTAssertEqual(error as? AppError, .keyExpiredOrIncompatible)
                }
            }
        }
    }

    func testDecryptsWithAnyPrivateKeyWithoutKeyID() throws {
        let keys = [RSA2048, RSA4096]
        let interface = try makeInterface(publicKeys: keys, privateKeys: keys)

        for key in keys {
            let encrypted = try makeInterface(key).encrypt(plainData: plainData, keyID: nil, armored: false)
            XCTAssertEqual(try interface.decrypt(encryptedData: encrypted, keyID: nil, passphrase: key.passphrase), plainData)
        }
    }

    func testDecryptsWithAnyPrivateKeyWithDifferentPassphrases() throws {
        let keys = [ED25519, NISTP384, RSA3072_NO_PASSPHRASE]
        let interface = try makeInterface(publicKeys: keys, privateKeys: keys)

        for key in keys {
            let encrypted = try makeInterface(key).encrypt(plainData: plainData, keyID: nil, armored: false)
            XCTAssertEqual(try interface.decrypt(encryptedData: encrypted, keyID: nil, passphrase: key.passphrase), plainData)
        }
        let encrypted = try makeInterface(NISTP384).encrypt(plainData: plainData, keyID: nil, armored: false)
        for passphrase in [ED25519.passphrase, "wrong"] {
            XCTAssertThrowsError(try interface.decrypt(encryptedData: encrypted, keyID: nil, passphrase: passphrase)) { error in
                XCTAssertEqual(error as? AppError, .wrongPassphrase)
            }
        }
    }

    func testCardStubDoesNotPreventDecryptionWithOtherKey() throws {
        for stub in [CARD_STUB, CARD_STUB_OFFLINE_PRIMARY] {
            let interface = try makeInterface(publicKeys: [stub, ED25519], privateKeys: [stub, ED25519])
            let encrypted = try makeInterface(ED25519).encrypt(plainData: plainData, keyID: nil, armored: false)

            XCTAssertEqual(try interface.decrypt(encryptedData: encrypted, keyID: nil, passphrase: ED25519.passphrase), plainData)
        }
    }

    func testDecryptsOnlyWithKeyOfKeyID() throws {
        let keys = [RSA2048, RSA4096]
        let interface = try makeInterface(publicKeys: keys, privateKeys: keys)
        let encrypted = try interface.encrypt(plainData: plainData, keyID: RSA4096.fingerprint, armored: false)

        XCTAssertEqual(try interface.decrypt(encryptedData: encrypted, keyID: RSA4096.fingerprint, passphrase: RSA4096.passphrase), plainData)
        XCTAssertThrowsError(try interface.decrypt(encryptedData: encrypted, keyID: RSA2048.fingerprint, passphrase: RSA2048.passphrase)) { error in
            XCTAssertEqual(error as? AppError, .keyExpiredOrIncompatible)
        }
    }

    func testExtractKeysFromArmored() throws {
        let interface = try GopenPGPInterface(publicArmoredKey: RSA2048.publicKey, privateArmoredKey: RSA2048.privateKey)

        let keys = interface.extractKeysFromArmored(str: ED25519_NISTP384.publicKeys)

        XCTAssertEqual(keys.count, 2)
        XCTAssertTrue(keys.allSatisfy { $0.hasPrefix("-----BEGIN PGP PUBLIC KEY BLOCK-----") })
        XCTAssertTrue(keys.allSatisfy { $0.hasSuffix("-----END PGP PUBLIC KEY BLOCK-----") })
    }

    func testCreatePGPMessageAcceptsArmoredAndBinary() throws {
        let interface = try GopenPGPInterface(publicArmoredKey: RSA2048.publicKey, privateArmoredKey: RSA2048.privateKey)
        let armored = try interface.encrypt(plainData: plainData, keyID: nil, armored: true)
        let binary = try interface.encrypt(plainData: plainData, keyID: nil, armored: false)

        let fromArmored = try XCTUnwrap(createPGPMessage(from: armored))
        let fromBinary = try XCTUnwrap(createPGPMessage(from: binary))

        XCTAssertFalse(try XCTUnwrap(fromArmored.getBinary()).isEmpty)
        XCTAssertEqual(fromBinary.getBinary(), binary)
    }

    private func makeInterface(_ key: PGPTestSet) throws -> GopenPGPInterface {
        try makeInterface(publicKeys: [key], privateKeys: [key])
    }

    private func makeInterface(publicKeys: [PGPTestSet], privateKeys: [PGPTestSet]) throws -> GopenPGPInterface {
        try GopenPGPInterface(
            publicArmoredKey: publicKeys.map(\.publicKey).joined(separator: "\n"),
            privateArmoredKey: privateKeys.map(\.privateKey).joined(separator: "\n")
        )
    }

    private func assertRoundTrip(_ interface: PGPInterface, keyID: String, passphrase: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let armored = try interface.encrypt(plainData: plainData, keyID: keyID, armored: true)
        let binary = try interface.encrypt(plainData: plainData, keyID: keyID, armored: false)

        XCTAssertTrue(armored.starts(with: Data("-----BEGIN PGP MESSAGE-----".utf8)), file: file, line: line)
        XCTAssertFalse(binary.starts(with: Data("-----BEGIN PGP MESSAGE-----".utf8)), file: file, line: line)
        XCTAssertEqual(try interface.decrypt(encryptedData: armored, keyID: keyID, passphrase: passphrase), plainData, file: file, line: line)
        XCTAssertEqual(try interface.decrypt(encryptedData: binary, keyID: keyID, passphrase: passphrase), plainData, file: file, line: line)
    }
}
