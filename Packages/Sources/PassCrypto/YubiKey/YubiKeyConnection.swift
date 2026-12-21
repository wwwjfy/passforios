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
@preconcurrency import YubiKit

/// YubiKit reports connections on threads of its own, so the state is kept behind a lock. Callbacks run outside of it.
final class YubiKeyConnection: NSObject, Sendable {
    private struct State {
        var accessoryConnection: YKFAccessoryConnection?
        var smartCardConnection: YKFSmartCardConnection?
        var nfcConnection: YKFNFCConnection?

        var connectionCallback: ((_ connection: YKFConnectionProtocol) -> Void)?
        var disconnectionCallback: ((_ connection: YKFConnectionProtocol?, _ error: Error?) -> Void)?

        var connection: YKFConnectionProtocol? {
            accessoryConnection ?? smartCardConnection ?? nfcConnection
        }
    }

    private let state = OSAllocatedUnfairLock(uncheckedState: State())

    override init() {
        super.init()
        YubiKitManager.shared.delegate = self
    }

    func startConnection() async -> YKFConnectionProtocol {
        await withCheckedContinuation { continuation in
            startConnection { connection in
                continuation.resume(returning: connection)
            }
        }
    }

    func didDisconnect(handler: @escaping (_ connection: YKFConnectionProtocol?, _ error: Error?) -> Void) {
        state.withLockUnchecked { $0.disconnectionCallback = handler }
    }

    private func startConnection(completion: @escaping (_ connection: YKFConnectionProtocol) -> Void) {
        YubiKitManager.shared.delegate = self

        let openConnection = state.withLockUnchecked { state in
            if state.connection == nil {
                state.connectionCallback = completion
            }
            return state.connection
        }
        if let openConnection {
            completion(openConnection)
        } else if YubiKitDeviceCapabilities.supportsISO7816NFCTags {
            YubiKitManager.shared.startNFCConnection()
        }
    }

    private func connected(_ connection: YKFConnectionProtocol, update: (inout State) -> Void) {
        let callback = state.withLockUnchecked { state in
            update(&state)
            defer { state.connectionCallback = nil }
            return state.connectionCallback
        }
        callback?(connection)
    }

    private func disconnected(_ connection: YKFConnectionProtocol?, error: Error?, update: (inout State) -> Void = { _ in }) {
        let callback = state.withLockUnchecked { state in
            update(&state)
            state.connectionCallback = nil
            defer { state.disconnectionCallback = nil }
            return state.disconnectionCallback
        }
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
