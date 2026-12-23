//
//  ApplicationRelatedDataTest.swift
//  PassCryptoTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import XCTest

@testable import PassCrypto

final class ApplicationRelatedDataTest: XCTestCase {
    private let yubiKeyHistorical: [UInt8] = [0x00, 0x73, 0x00, 0x00, 0xE0, 0x05, 0x90, 0x00]
    private let rsaAttributes: [UInt8] = [0x01, 0x08, 0x00, 0x00, 0x20, 0x00]

    func testReadsCommandChainingAndRSA() throws {
        let data = try ApplicationRelatedData(parsing: reply(historical: yubiKeyHistorical, decryptionAttributes: rsaAttributes))

        XCTAssertTrue(data.isCommandChaining)
        XCTAssertEqual(data.decryptionAlgorithm, .rsa)
    }

    func testReadsNoCommandChainingAndOtherAlgorithms() throws {
        let historical: [UInt8] = [0x00, 0x73, 0x00, 0x00, 0x40, 0x05, 0x90, 0x00]
        let ecdhAttributes: [UInt8] = [0x12, 0x2B, 0x06, 0x01, 0x04, 0x01, 0x97, 0x55, 0x01, 0x05, 0x01]

        let data = try ApplicationRelatedData(parsing: reply(historical: historical, decryptionAttributes: ecdhAttributes))

        XCTAssertFalse(data.isCommandChaining)
        XCTAssertEqual(data.decryptionAlgorithm, .others)
    }

    func testShortHistoricalBytesMeanNoCommandChaining() throws {
        for count in 0 ..< 4 {
            let data = try ApplicationRelatedData(parsing: reply(historical: Array(yubiKeyHistorical.prefix(count)), decryptionAttributes: rsaAttributes))

            XCTAssertFalse(data.isCommandChaining, "\(count) historical bytes")
            XCTAssertEqual(data.decryptionAlgorithm, .rsa)
        }
    }

    func testEmptyDecryptionAttributesAreNotRSA() throws {
        let data = try ApplicationRelatedData(parsing: reply(historical: yubiKeyHistorical, decryptionAttributes: []))

        XCTAssertEqual(data.decryptionAlgorithm, .others)
    }

    func testUnreadableRepliesThrow() {
        for data in [Data(), Data([0x6E, 0x05, 0x01]), Data([0x6E, 0x02, 0x5F, 0x52])] {
            XCTAssertThrowsError(try ApplicationRelatedData(parsing: data), "\([UInt8](data))") { error in
                XCTAssertEqual(error as? AppError, ApplicationRelatedData.unreadableError)
            }
        }
    }

    private func reply(historical: [UInt8], decryptionAttributes: [UInt8]) -> Data {
        let discretionary = tlv([0xC2], decryptionAttributes)
        return Data(tlv([0x6E], tlv([0x5F, 0x52], historical) + tlv([0x73], discretionary)))
    }

    private func tlv(_ tag: [UInt8], _ value: [UInt8]) -> [UInt8] {
        tag + [UInt8(value.count)] + value
    }
}
