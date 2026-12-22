//
//  PublicKeyEncryptedSessionKeyTest.swift
//  PassCryptoTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassTestKeys
import XCTest

@testable import PassCrypto

final class PublicKeyEncryptedSessionKeyTest: XCTestCase {
    private let keyID = [UInt8](repeating: 0xAB, count: 8)

    /// Message and value recorded with the fork's `HelperPassGetEncryptedMPI1`, which this reader replaces.
    func testMatchesForkHelperOnRSAMessage() throws {
        let message = try XCTUnwrap(Data(base64Encoded: """
        wcBMA7vxjoJYaFt9AQf/baKZJtz5AY14EfZTq31COmTYUby+NW31XKxX273hm3Ty3LGp2lxNRep5uU+79iXPZLOEkMmGQVlsz41WK3wk6z3whpnm/YbkvAACYmnxcjz3\
        GZYJMptVWnVEiVBPQznRBoOq5ntL2d9MsVkbHL2TDwsxsfTadjpULZvf8jjL3Ao+D8Avn54wG3991JBQv6kHV4hb8Rz2sP4bu36xqbfoBzA+8TOLnsQSU0TJIXAJb3CF\
        J+3fD3MgSMiWXtkUANGXLh3DGZgt5lMhaz9LsEVxDEWlOmMSkL1sXMgcfS37jo3t+xuzUcdBv8n/0I2aWQ3wFgNu5QyFTq8Yx6LByry0wtI4Adx9SoGZlVVQe067r5oS\
        uyXXWsjW0GNVQnpUFee9ad/NShPc5PhTpw730ljs0KYwFpbKE990tWE=
        """))
        let expected = """
        6da29926dcf9018d7811f653ab7d423a64d851bcbe356df55cac57dbbde19b74f2dcb1a9da5c4d45ea79b94fbbf625cf64b38490c98641596ccf8d562b7c24eb\
        3df08699e6fd86e4bc00026269f1723cf7199609329b555a754489504f4339d10683aae67b4bd9df4cb1591b1cbd930f0b31b1f4da763a542d9bdff238cbdc0a\
        3e0fc02f9f9e301b7f7dd49050bfa90757885bf11cf6b0fe1bbb7eb1a9b7e807303ef1338b9ec4125344c92170096f708527eddf0f732048c8965ed91400d197\
        2e1dc319982de653216b3f4bb045710c45a53a631290bd6c5cc81c7d2dfb8e8dedfb1bb351c741bfc9ffd08d9a590df016036ee50c854eaf18c7a2c1cabcb4c2
        """

        let mpi1 = try XCTUnwrap(PublicKeyEncryptedSessionKey.encryptedMPI1(fromBinaryMessage: message))

        XCTAssertEqual(mpi1.map { String(format: "%02x", $0) }.joined(), expected)
    }

    func testReadsArmoredMessageFromApp() throws {
        let interface = try GopenPGPInterface(publicArmoredKey: RSA2048.publicKey, privateArmoredKey: RSA2048.privateKey)
        let ciphertext = try interface.encrypt(plainData: Data("secret".utf8), keyID: nil, armored: true)
        let binary = try XCTUnwrap(createPGPMessage(from: ciphertext)?.getBinary())

        let mpi1 = try XCTUnwrap(PublicKeyEncryptedSessionKey.encryptedMPI1(fromBinaryMessage: binary))

        XCTAssertTrue((250 ... 256).contains(mpi1.count))
    }

    func testReadsLegacyHeaderAndKeepsLeadingZeroBits() {
        let body = [3] + keyID + [1, 0x00, 0x0F, 0x7F, 0xFF]
        let message = Data([0x84, UInt8(body.count)] + body)

        XCTAssertEqual(PublicKeyEncryptedSessionKey.encryptedMPI1(fromBinaryMessage: message), Data([0x7F, 0xFF]))
    }

    func testSkipsPacketsBeforeTheSessionKeyPacket() {
        let marker: [UInt8] = [0xCA, 0x03, 0x50, 0x47, 0x50]
        let body = [3] + keyID + [2, 0x00, 0x08, 0x42]
        let message = Data(marker + [0xC1, UInt8(body.count)] + body)

        XCTAssertEqual(PublicKeyEncryptedSessionKey.encryptedMPI1(fromBinaryMessage: message), Data([0x42]))
    }

    func testReadsTwoOctetLength() {
        let mpi = [UInt8](repeating: 0x5A, count: 256)
        let body = [3] + keyID + [1, 0x08, 0x00] + mpi
        let length = body.count - 192
        let message = Data([0xC1, UInt8(length >> 8 + 192), UInt8(length & 0xFF)] + body)

        XCTAssertEqual(PublicKeyEncryptedSessionKey.encryptedMPI1(fromBinaryMessage: message), Data(mpi))
    }

    func testRejectsNonRSAAndUnsupportedPackets() {
        let ecdh = [3] + keyID + [18, 0x00, 0x08, 0x42]
        let version6 = [6, 0, 1, 0x00, 0x08, 0x42] as [UInt8]
        let truncated = [3] + keyID + [1, 0x08, 0x00, 0x01]
        let dataOnly: [UInt8] = [0xD2, 0xE0, 0x00]

        for body in [ecdh, version6, truncated] {
            XCTAssertNil(PublicKeyEncryptedSessionKey.encryptedMPI1(fromBinaryMessage: Data([0xC1, UInt8(body.count)] + body)))
        }
        XCTAssertNil(PublicKeyEncryptedSessionKey.encryptedMPI1(fromBinaryMessage: Data(dataOnly)))
        XCTAssertNil(PublicKeyEncryptedSessionKey.encryptedMPI1(fromBinaryMessage: Data()))
    }
}
