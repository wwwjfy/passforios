//
//  YubiKeyConnection.swift
//  PassCrypto
//
//  Copyright (C) 2024 Mingshen Sun.
//
//  This file is part of yubioath-ios, modified from the original.
//  Original code Copyright Yubico 2022.
//
//  Licensed under the Apache License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License.
//  You may obtain a copy of the License at
//
//  http://www.apache.org/licenses/LICENSE-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//  See the License for the specific language governing permissions and
//  limitations under the License.
//

import Foundation
import os
import PassCore
@preconcurrency import YubiKit

/// YubiKit reports connections on threads of its own, so the state is kept behind a lock. Callbacks run outside of it.
final class YubiKeyConnection: NSObject, Sendable {
    typealias ConnectionCallback = (Result<YKFConnectionProtocol, Error>) -> Void

    private struct State {
        var accessoryConnection: YKFAccessoryConnection?
        var smartCardConnection: YKFSmartCardConnection?
        var nfcConnection: YKFNFCConnection?

        var connectionCallback: ConnectionCallback?
        var disconnectionCallback: ((_ connection: YKFConnectionProtocol?, _ error: Error?) -> Void)?

        var connection: YKFConnectionProtocol? {
            accessoryConnection ?? smartCardConnection ?? nfcConnection
        }
    }

    static let nfcUnavailableError = AppError.yubiKey(.connection(message: "This device cannot read a YubiKey over NFC."))
    static let connectionFailedError = AppError.yubiKey(.connection(message: "Failed to connect to the YubiKey."))
    static let replacedError = AppError.yubiKey(.connection(message: "Another YubiKey connection was started."))

    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    private let supportsNFC: @Sendable () -> Bool
    private let startNFCConnection: @Sendable () -> Void

    init(
        supportsNFC: @escaping @Sendable () -> Bool = { YubiKitDeviceCapabilities.supportsISO7816NFCTags },
        startNFCConnection: @escaping @Sendable () -> Void = { YubiKitManager.shared.startNFCConnection() }
    ) {
        self.supportsNFC = supportsNFC
        self.startNFCConnection = startNFCConnection
        super.init()
        YubiKitManager.shared.delegate = self
    }

    /// Throws when no connection can be made, the NFC sheet is cancelled or fails, or the key disconnects before it is ready.
    func startConnection() async throws -> YKFConnectionProtocol {
        try await withCheckedThrowingContinuation { continuation in
            startConnection { result in
                switch result {
                case let .success(connection):
                    continuation.resume(returning: connection)
                case let .failure(error):
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func didDisconnect(handler: @escaping (_ connection: YKFConnectionProtocol?, _ error: Error?) -> Void) {
        state.withLockUnchecked { $0.disconnectionCallback = handler }
    }

    private func startConnection(completion: @escaping ConnectionCallback) {
        YubiKitManager.shared.delegate = self

        if let openConnection = state.withLockUnchecked(\.connection) {
            completion(.success(openConnection))
            return
        }
        guard supportsNFC() else {
            completion(.failure(Self.nfcUnavailableError))
            return
        }
        let replaced = state.withLockUnchecked { state in
            defer { state.connectionCallback = completion }
            return state.connectionCallback
        }
        replaced?(.failure(Self.replacedError))
        startNFCConnection()
    }

    private func connected(_ connection: YKFConnectionProtocol, update: (inout State) -> Void) {
        let callback = state.withLockUnchecked { state in
            update(&state)
            defer { state.connectionCallback = nil }
            return state.connectionCallback
        }
        callback?(.success(connection))
    }

    private func disconnected(_ connection: YKFConnectionProtocol?, error: Error?, update: (inout State) -> Void = { _ in }) {
        let (pending, callback) = state.withLockUnchecked { state in
            update(&state)
            defer {
                state.connectionCallback = nil
                state.disconnectionCallback = nil
            }
            return (state.connectionCallback, state.disconnectionCallback)
        }
        pending?(.failure(error ?? Self.connectionFailedError))
        callback?(connection, error)
    }
}

extension YubiKeyConnection: YKFManagerDelegate {
    func didConnectNFC(_ connection: YKFNFCConnection) {
        connected(connection) { $0.nfcConnection = connection }
    }

    func didDisconnectNFC(_ connection: YKFNFCConnection, error: Error?) {
        disconnected(connection, error: error) { $0.nfcConnection = nil }
    }

    func didFailConnectingNFC(_ error: Error) {
        disconnected(nil, error: error)
    }

    func didConnectAccessory(_ connection: YKFAccessoryConnection) {
        connected(connection) { $0.accessoryConnection = connection }
    }

    func didDisconnectAccessory(_ connection: YKFAccessoryConnection, error: Error?) {
        disconnected(connection, error: error) { $0.accessoryConnection = nil }
    }

    func didConnectSmartCard(_ connection: YKFSmartCardConnection) {
        connected(connection) { $0.smartCardConnection = connection }
    }

    func didDisconnectSmartCard(_ connection: YKFSmartCardConnection, error: Error?) {
        disconnected(connection, error: error) { $0.smartCardConnection = nil }
    }
}
