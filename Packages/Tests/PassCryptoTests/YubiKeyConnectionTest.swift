//
//  YubiKeyConnectionTest.swift
//  PassCryptoTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import XCTest
@preconcurrency import YubiKit

@testable import PassCrypto

final class YubiKeyConnectionTest: XCTestCase {
    private struct ConnectionError: Error {}

    func testStartReturnsTheConnectionReportedOnAnotherThread() async throws {
        let connection = YubiKeyConnection()
        let reported = try makeNFCConnection()

        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) {
            connection.didConnectNFC(reported)
        }
        let started = await connection.startConnection()
        let startedAgain = await connection.startConnection()

        XCTAssertTrue(started === reported)
        XCTAssertTrue(startedAgain === reported)
    }

    func testDisconnectHandlerRunsOnce() throws {
        let connection = YubiKeyConnection()
        let nfcConnection = try makeNFCConnection()
        var disconnected: [YKFConnectionProtocol?] = []
        connection.didDisconnect { connection, _ in disconnected.append(connection) }

        connection.didConnectNFC(nfcConnection)
        connection.didDisconnectNFC(nfcConnection, error: ConnectionError())
        connection.didFailConnectingNFC(ConnectionError())

        XCTAssertEqual(disconnected.count, 1)
        XCTAssertTrue(disconnected.first! === nfcConnection)
    }

    private func makeNFCConnection() throws -> YKFNFCConnection {
        let type: NSObject.Type = YKFNFCConnection.self
        return try XCTUnwrap(type.init() as? YKFNFCConnection)
    }
}
