//
//  KeyCorpusTest.swift
//  PassCryptoTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Gopenpgp
import PassCore
import PassTestKeys
import XCTest

@testable import PassCrypto

/// Keys GopenPGP rejects as they are: the ones read nevertheless, and the ones which are not supported.
final class KeyCorpusTest: XCTestCase {
    private let plainData = Data("Hello World!".utf8)

    // MARK: Read by GopenPGP

    func testSeveralKeysInOneBlock() throws {
        let publicKey = try joinBlocks(RSA2048_RSA4096.publicKeys, as: "PGP PUBLIC KEY BLOCK")
        let privateKey = try joinBlocks(RSA2048_RSA4096.privateKeys, as: "PGP PRIVATE KEY BLOCK")
        assertRejectedAsIs(publicKey)
        assertRejectedAsIs(privateKey)

        let interface = try makeGopenPGPInterface(publicKey, privateKey)

        XCTAssertEqual(Set(interface.shortKeyID), Set(RSA2048_RSA4096.fingerprints.map { $0.uppercased() }))
        try assertRoundTrip(interface, keyID: nil, passphrase: "passforios")
        for fingerprint in RSA2048_RSA4096.fingerprints {
            XCTAssertTrue(interface.containsPrivateKey(with: fingerprint))
            try assertRoundTrip(interface, keyID: fingerprint, passphrase: "passforios")
        }
    }

    func testSeveralKeysInOneBlockAreAllRecipients() throws {
        let interface = try makeGopenPGPInterface(
            joinBlocks(RSA2048_RSA4096.publicKeys, as: "PGP PUBLIC KEY BLOCK"),
            joinBlocks(RSA2048_RSA4096.privateKeys, as: "PGP PRIVATE KEY BLOCK")
        )

        let encrypted = try interface.encrypt(plainData: plainData, keyID: RSA2048.fingerprint, armored: false)

        for key in [RSA2048, RSA4096] {
            let recipient = try GopenPGPInterface(publicArmoredKey: key.publicKey, privateArmoredKey: key.privateKey)
            XCTAssertEqual(try recipient.decrypt(encryptedData: encrypted, keyID: nil, passphrase: key.passphrase), plainData)
        }
    }

    func testSeveralKeysInOneBlockWithDifferentPassphrases() throws {
        let interface = try makeGopenPGPInterface(
            joinBlocks(ED25519_NISTP384.publicKeys, as: "PGP PUBLIC KEY BLOCK"),
            joinBlocks(ED25519_NISTP384.privateKeys, as: "PGP PRIVATE KEY BLOCK")
        )
        let sender = try GopenPGPInterface(publicArmoredKey: NISTP384.publicKey, privateArmoredKey: NISTP384.privateKey)
        let encrypted = try sender.encrypt(plainData: plainData, keyID: nil, armored: false)

        XCTAssertEqual(try interface.decrypt(encryptedData: encrypted, keyID: nil, passphrase: NISTP384.passphrase), plainData)
        for passphrase in [ED25519.passphrase, "wrong"] {
            XCTAssertThrowsError(try interface.decrypt(encryptedData: encrypted, keyID: nil, passphrase: passphrase)) { error in
                XCTAssertEqual(error as? AppError, .wrongPassphrase)
            }
        }
    }

    func testArmorWithoutLineBreaks() throws {
        let publicKey = joinLines(RSA2048.publicKey)
        let privateKey = joinLines(RSA2048.privateKey)
        assertRejectedAsIs(publicKey)
        assertRejectedAsIs(privateKey)

        let interface = try makeGopenPGPInterface(publicKey, privateKey)

        try assertRoundTrip(interface, keyID: RSA2048.fingerprint, passphrase: RSA2048.passphrase)
    }

    func testCardStubs() throws {
        for key in [CARD_STUB, CARD_STUB_OFFLINE_PRIMARY] {
            assertRejectedAsIs(key.privateKey)

            let interface = try makeGopenPGPInterface(key.publicKey, key.privateKey)

            XCTAssertTrue(interface.containsPrivateKey(with: key.fingerprint))
            let encrypted = try interface.encrypt(plainData: plainData, keyID: key.fingerprint, armored: false)
            XCTAssertThrowsError(try interface.decrypt(encryptedData: encrypted, keyID: key.fingerprint, passphrase: key.passphrase))
            let owner = try GopenPGPInterface(publicArmoredKey: NO_USER_ID.publicKey, privateArmoredKey: NO_USER_ID.privateKey)
            XCTAssertEqual(try owner.decrypt(encryptedData: encrypted, keyID: nil, passphrase: NO_USER_ID.passphrase), plainData)
        }
    }

    func testPublicKeyWithoutUserID() throws {
        assertRejectedAsIs(NO_USER_ID.publicKey)

        let interface = try makeGopenPGPInterface(NO_USER_ID.publicKey, NO_USER_ID.privateKey)

        XCTAssertEqual(interface.shortKeyID, [NO_USER_ID.fingerprint.uppercased()])
        try assertRoundTrip(interface, keyID: NO_USER_ID.fingerprint, passphrase: NO_USER_ID.passphrase)
    }

    func testPublicKeyWithoutUserIDNeedsMatchingPrivateKey() {
        XCTAssertThrowsError(try GopenPGPInterface(publicArmoredKey: NO_USER_ID.publicKey, privateArmoredKey: RSA2048.privateKey))
    }

    func testExpiredKeyInBlockStillDecrypts() throws {
        let interface = try makePGPInterface(
            publicArmoredKey: joinBlocks(ED25519.publicKey + "\n" + EXPIRED.publicKey, as: "PGP PUBLIC KEY BLOCK"),
            privateArmoredKey: joinBlocks(ED25519.privateKey + "\n" + EXPIRED.privateKey, as: "PGP PRIVATE KEY BLOCK")
        )
        let sender = try GopenPGPInterface(publicArmoredKey: ED25519.publicKey, privateArmoredKey: ED25519.privateKey)
        let encrypted = try sender.encrypt(plainData: plainData, keyID: nil, armored: false)

        XCTAssertEqual(try interface.decrypt(encryptedData: encrypted, keyID: nil, passphrase: ED25519.passphrase), plainData)
        XCTAssertThrowsError(try interface.encrypt(plainData: plainData, keyID: nil, armored: false)) { error in
            XCTAssertTrue(error.localizedDescription.contains(EXPIRED.fingerprint), error.localizedDescription)
        }
    }

    // MARK: Not supported

    func testTwofishProtectedPrivateKeyIsNotSupported() {
        assertNotSupported(publicKey: TWOFISH_PROTECTED.publicKey, privateKey: TWOFISH_PROTECTED.privateKey)
    }

    func testRIPEMD160SignedKeyIsNotSupported() {
        assertNotSupported(publicKey: RIPEMD160_SIGNED.publicKey, privateKey: RIPEMD160_SIGNED.privateKey)
        assertNotSupported(publicKey: RIPEMD160_SIGNED.publicKey, privateKey: "")
    }

    func testSeveralKeysInOneBlockWithUnsupportedKey() throws {
        try assertNotSupported(
            publicKey: joinBlocks(RSA2048_RSA4096.publicKeys + "\n" + RIPEMD160_SIGNED.publicKey, as: "PGP PUBLIC KEY BLOCK"),
            privateKey: RSA2048_RSA4096.privateKeys
        )
    }

    // MARK: Helpers

    private func makeGopenPGPInterface(_ publicKey: String, _ privateKey: String) throws -> GopenPGPInterface {
        try XCTUnwrap(makePGPInterface(publicArmoredKey: publicKey, privateArmoredKey: privateKey) as? GopenPGPInterface)
    }

    private func assertNotSupported(publicKey: String, privateKey: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try makePGPInterface(publicArmoredKey: publicKey, privateArmoredKey: privateKey), file: file, line: line) { error in
            XCTAssertEqual(error as? AppError, .pgpKeyNotSupported, file: file, line: line)
        }
    }

    private func assertRejectedAsIs(_ armoredKey: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNil(CryptoNewKeyFromArmored(armoredKey, nil), file: file, line: line)
    }

    private func assertRoundTrip(_ interface: PGPInterface, keyID: String?, passphrase: String, file: StaticString = #filePath, line: UInt = #line) throws {
        for armored in [true, false] {
            let encrypted = try interface.encrypt(plainData: plainData, keyID: keyID, armored: armored)
            XCTAssertEqual(try interface.decrypt(encryptedData: encrypted, keyID: keyID, passphrase: passphrase), plainData, file: file, line: line)
        }
    }

    /// Joins armored blocks to a single one, like `gpg --armor --export` with several keys.
    private func joinBlocks(_ blocks: String, as type: String) throws -> String {
        let data = try blocks.components(separatedBy: "-----BEGIN").dropFirst().reduce(into: Data()) { data, block in
            try data.append(XCTUnwrap(ArmorUnarmor("-----BEGIN" + block, nil)))
        }
        return ArmorArmorWithType(data, type, nil)
    }

    private func joinLines(_ block: String) -> String {
        let parts = block.components(separatedBy: "\n\n")
        let lines = parts[1].components(separatedBy: "\n")
        let checksum = lines.firstIndex { $0.hasPrefix("=") } ?? lines.count - 1
        return parts[0] + "\n\n" + lines[..<checksum].joined() + "\n" + lines[checksum...].joined(separator: "\n")
    }
}
