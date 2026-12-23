//
//  YubiKeyConnectionTest.swift
//  PassCryptoTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import os
import PassCore
import XCTest
@preconcurrency import YubiKit

@testable import PassCrypto

final class YubiKeyConnectionTest: XCTestCase {
    private struct ConnectionError: Error {}

    func testStartReturnsTheConnectionReportedOnAnotherThread() async throws {
        let connection = makeConnection()
        let reported = try makeNFCConnection()

        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) {
            connection.didConnectNFC(reported)
        }
        let started = try await connection.startConnection()
        let startedAgain = try await connection.startConnection()

        XCTAssertTrue(started === reported)
        XCTAssertTrue(startedAgain === reported)
    }

    func testStartStartsNFCOnce() async throws {
        let starts = OSAllocatedUnfairLock(initialState: 0)
        let reported = try makeNFCConnection()
        let connection = makeConnection { starts.withLock { $0 += 1 } }

        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) {
            connection.didConnectNFC(reported)
        }
        _ = try await connection.startConnection()
        _ = try await connection.startConnection()

        XCTAssertEqual(starts.withLock { $0 }, 1)
    }

    func testCancellingTheNFCSheetThrows() async {
        let connection = makeConnection()

        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) {
            connection.didFailConnectingNFC(ConnectionError())
        }

        await assertStartThrows(connection) { XCTAssertTrue($0 is ConnectionError, "\($0)") }
    }

    func testDisconnectingBeforeTheConnectionIsReadyThrows() async throws {
        let connection = makeConnection()
        let nfcConnection = try makeNFCConnection()

        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) {
            connection.didDisconnectNFC(nfcConnection, error: nil)
        }

        await assertStartThrows(connection) {
            XCTAssertEqual($0 as? AppError, YubiKeyConnection.connectionFailedError)
        }
    }

    func testStartWithoutNFCThrowsAtOnce() async {
        let connection = YubiKeyConnection(supportsNFC: { false }, startNFCConnection: { XCTFail("NFC started") })

        await assertStartThrows(connection) {
            XCTAssertEqual($0 as? AppError, YubiKeyConnection.nfcUnavailableError)
        }
    }

    func testStartingAgainEndsTheWaitingStart() async throws {
        let connection = makeConnection()
        let reported = try makeNFCConnection()

        let first = Task { try await connection.startConnection() }
        try await Task.sleep(for: .milliseconds(100))
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) {
            connection.didConnectNFC(reported)
        }
        let second = try await connection.startConnection()

        XCTAssertTrue(second === reported)
        do {
            _ = try await first.value
            XCTFail("The first start returned")
        } catch {
            XCTAssertEqual(error as? AppError, YubiKeyConnection.replacedError)
        }
    }

    func testDisconnectHandlerRunsOnce() throws {
        let connection = makeConnection()
        let nfcConnection = try makeNFCConnection()
        var disconnected: [YKFConnectionProtocol?] = []
        connection.didDisconnect { connection, _ in disconnected.append(connection) }

        connection.didConnectNFC(nfcConnection)
        connection.didDisconnectNFC(nfcConnection, error: ConnectionError())
        connection.didFailConnectingNFC(ConnectionError())

        XCTAssertEqual(disconnected.count, 1)
        XCTAssertTrue(disconnected.first! === nfcConnection)
    }

    private func makeConnection(startNFCConnection: @escaping @Sendable () -> Void = {}) -> YubiKeyConnection {
        YubiKeyConnection(supportsNFC: { true }, startNFCConnection: startNFCConnection)
    }

    private func assertStartThrows(
        _ connection: YubiKeyConnection,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ check: (Error) -> Void
    ) async {
        do {
            _ = try await connection.startConnection()
            XCTFail("startConnection returned", file: file, line: line)
        } catch {
            check(error)
        }
    }

    private func makeNFCConnection() throws -> YKFNFCConnection {
        let type: NSObject.Type = YKFNFCConnection.self
        return try XCTUnwrap(type.init() as? YKFNFCConnection)
    }
}
