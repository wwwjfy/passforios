//
//  YubiKeyTest.swift
//  PassCryptoTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Gopenpgp
import PassCore
import PassTestKeys
import XCTest
import YubiKit

@testable import PassCrypto

final class YubiKeyTest: XCTestCase {
    func testChunkPadsAndSplits() {
        let chunks = YubiKeyAPDU.chunk(data: Data(repeating: 0xAB, count: 300))

        XCTAssertEqual(chunks.map(\.count), [254, 47])
        XCTAssertEqual(chunks[0].first, 0x00)
        XCTAssertEqual(chunks[0].dropFirst().first, 0xAB)
    }

    func testDecipherChained() throws {
        let apdus = YubiKeyAPDU.decipherChained(data: Data(repeating: 0xAB, count: 300))

        XCTAssertEqual(apdus.count, 2)
        let first = try apduBytes(apdus[0])
        let last = try apduBytes(apdus[1])
        XCTAssertEqual(Array(first.prefix(5)), [0x10, 0x2A, 0x80, 0x86, 254])
        XCTAssertEqual(first.count, 5 + 254)
        XCTAssertEqual(Array(last.prefix(5)), [0x00, 0x2A, 0x80, 0x86, 47])
        XCTAssertEqual(last.count, 5 + 47 + 1)
        XCTAssertEqual(last.last, 0x00)
    }

    func testDecipherExtended() {
        let apdus = YubiKeyAPDU.decipherExtended(data: Data([1, 2, 3]))

        XCTAssertEqual(apdus.count, 1)
        XCTAssertEqual(apdus[0].cla, 0x00)
        XCTAssertEqual(apdus[0].ins, 0x2A)
        XCTAssertEqual(apdus[0].p1, 0x80)
        XCTAssertEqual(apdus[0].p2, 0x86)
        XCTAssertEqual(apdus[0].data, Data([1, 2, 3]))
        XCTAssertEqual(apdus[0].type, .extended)
    }

    /// The card returns the deciphered session key as algorithm byte + key + 2-byte checksum.
    func testDecryptDataWithDecipheredSessionKey() throws {
        let (ciphertext, sessionKey) = try encryptWithRSA2048(Data("secret".utf8))
        let algorithmIDs: [String: UInt8] = ["3des": 2, "cast5": 3, "aes128": 7, "aes192": 8, "aes256": 9]
        let algorithmID = try XCTUnwrap(algorithmIDs[sessionKey.algo])
        let deciphered = try Data([algorithmID]) + XCTUnwrap(sessionKey.key) + Data([0x00, 0x00])

        XCTAssertEqual(try decryptData(deciphered: deciphered, ciphertext: ciphertext), Data("secret".utf8))
    }

    func testDecryptDataRejectsUnknownAlgorithm() throws {
        let (ciphertext, sessionKey) = try encryptWithRSA2048(Data("secret".utf8))
        let deciphered = try Data([0x01]) + XCTUnwrap(sessionKey.key) + Data([0x00, 0x00])

        XCTAssertThrowsError(try decryptData(deciphered: deciphered, ciphertext: ciphertext)) { error in
            XCTAssertEqual(error as? AppError, .yubiKey(.decipher(message: "Failed to new session key.")))
        }
    }

    func testDecryptDataRejectsWrongSessionKey() throws {
        let (ciphertext, sessionKey) = try encryptWithRSA2048(Data("secret".utf8))
        let wrongKey = try Data(repeating: 0x11, count: XCTUnwrap(sessionKey.key).count)
        let deciphered = Data([0x09]) + wrongKey + Data([0x00, 0x00])

        XCTAssertThrowsError(try decryptData(deciphered: deciphered, ciphertext: ciphertext)) { error in
            assertSessionKeyDecryptionError(error)
        }
    }

    func testDecryptDataRejectsMessageWithoutDataPacket() throws {
        let (ciphertext, sessionKey) = try encryptWithRSA2048(Data("secret".utf8))
        let keyPacketOnly = try XCTUnwrap(createPGPMessage(from: ciphertext)?.splitMessage().keyPacket)
        let deciphered = try Data([0x09]) + XCTUnwrap(sessionKey.key) + Data([0x00, 0x00])

        XCTAssertThrowsError(try decryptData(deciphered: deciphered, ciphertext: keyPacketOnly)) { error in
            assertSessionKeyDecryptionError(error)
        }
    }

    private func assertSessionKeyDecryptionError(_ error: Error, file: StaticString = #filePath, line: UInt = #line) {
        guard case let .yubiKey(.decipher(message)) = error as? AppError else {
            XCTFail("Unexpected error \(error)", file: file, line: line)
            return
        }
        XCTAssertTrue(message.hasPrefix("Failed to decrypt with session key"), message, file: file, line: line)
    }

    private func encryptWithRSA2048(_ plainData: Data) throws -> (Data, CryptoSessionKey) {
        let interface = try GopenPGPInterface(publicArmoredKey: RSA2048.publicKey, privateArmoredKey: RSA2048.privateKey)
        let ciphertext = try interface.encrypt(plainData: plainData, keyID: nil, armored: false)

        var error: NSError?
        let privateKey = try XCTUnwrap(CryptoNewKeyFromArmored(RSA2048.privateKey, &error))
        let keyRing = try XCTUnwrap(CryptoNewKeyRing(try privateKey.unlock(Data(RSA2048.passphrase.utf8)), &error))
        let split = try XCTUnwrap(createPGPMessage(from: ciphertext)).splitMessage()
        let sessionKey = try keyRing.decryptSessionKey(split.keyPacket)
        return (ciphertext, sessionKey)
    }

    private func apduBytes(_ apdu: YKFAPDU) throws -> [UInt8] {
        try [UInt8](XCTUnwrap(apdu.value(forKey: "apduData") as? Data))
    }
}
