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

    func testMakePGPInterfacePrefersGopenPGP() throws {
        let interface = try makePGPInterface(publicArmoredKey: RSA2048.publicKey, privateArmoredKey: RSA2048.privateKey)

        XCTAssertTrue(interface is GopenPGPInterface)
    }

    func testMakePGPInterfaceRejectsMalformedKeys() {
        let malformed = "-----BEGIN PGP PUBLIC KEY BLOCK-----\n\nbm8ga2V5\n-----END PGP PUBLIC KEY BLOCK-----"

        XCTAssertThrowsError(try makePGPInterface(publicArmoredKey: malformed, privateArmoredKey: malformed))
    }

    func testGopenPGPRoundTrip() throws {
        let interface = try GopenPGPInterface(publicArmoredKey: RSA2048.publicKey, privateArmoredKey: RSA2048.privateKey)

        try assertRoundTrip(interface, keyID: RSA2048.fingerprint, passphrase: RSA2048.passphrase)
    }

    func testObjectivePGPRoundTrip() throws {
        let interface = try ObjectivePGPInterface(publicArmoredKey: RSA2048.publicKey, privateArmoredKey: RSA2048.privateKey)

        try assertRoundTrip(interface, keyID: RSA2048.fingerprint, passphrase: RSA2048.passphrase)
    }

    func testObjectivePGPInterfacesDoNotShareKeys() throws {
        _ = try ObjectivePGPInterface(publicArmoredKey: RSA4096.publicKey, privateArmoredKey: RSA4096.privateKey)

        let interface = try ObjectivePGPInterface(publicArmoredKey: RSA2048.publicKey, privateArmoredKey: RSA2048.privateKey)

        XCTAssertEqual(interface.shortKeyID, [RSA2048.fingerprint.uppercased()])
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

    private func assertRoundTrip(_ interface: PGPInterface, keyID: String, passphrase: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let armored = try interface.encrypt(plainData: plainData, keyID: keyID, armored: true)
        let binary = try interface.encrypt(plainData: plainData, keyID: keyID, armored: false)

        XCTAssertTrue(armored.starts(with: Data("-----BEGIN PGP MESSAGE-----".utf8)), file: file, line: line)
        XCTAssertFalse(binary.starts(with: Data("-----BEGIN PGP MESSAGE-----".utf8)), file: file, line: line)
        XCTAssertEqual(try interface.decrypt(encryptedData: armored, keyID: keyID, passphrase: passphrase), plainData, file: file, line: line)
        XCTAssertEqual(try interface.decrypt(encryptedData: binary, keyID: keyID, passphrase: passphrase), plainData, file: file, line: line)
    }
}
