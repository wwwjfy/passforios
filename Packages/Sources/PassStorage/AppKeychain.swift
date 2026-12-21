//
//  AppKeychain.swift
//  PassStorage
//
//  Created by Danny Moesch on 25.06.19.
//  Copyright © 2019 Bob Sun. All rights reserved.
//

import Foundation
import KeychainAccess
import Synchronization

public final class AppKeychain: KeyStore {
    /// `Keychain` is immutable and the keychain itself can be used from any thread.
    private nonisolated(unsafe) let keychain = Keychain(service: Globals.bundleIdentifier, accessGroup: Globals.groupIdentifier)
        .accessibility(.whenUnlockedThisDeviceOnly)
        .synchronizable(false)

    public init() {}

    public func add(string: String?, for key: String) {
        keychain[key] = string
    }

    public func contains(key: String) -> Bool {
        (try? keychain.contains(key)) ?? false
    }

    public func get(for key: String) -> String? {
        try? keychain.getString(key)
    }

    public func removeContent(for key: String) {
        try? keychain.remove(key)
    }

    public func removeAllContent() {
        try? keychain.removeAll()
    }

    public func removeAllContent(withPrefix prefix: String) {
        keychain.allKeys()
            .filter { $0.hasPrefix(prefix) }
            .forEach { try? keychain.remove($0) }
    }

    public static func getPGPKeyPassphraseKey(keyID: String) -> String {
        Globals.pgpKeyPassphrase + "-" + keyID
    }
}

/// A `KeyStore` kept in memory, used in UI test mode and unit tests so that they never touch keychain items.
public final class InMemoryAppKeychain: KeyStore {
    private let items = Mutex<[String: String]>([:])

    public init() {}

    public func add(string: String?, for key: String) {
        items.withLock { $0[key] = string }
    }

    public func contains(key: String) -> Bool {
        items.withLock { $0[key] != nil }
    }

    public func get(for key: String) -> String? {
        items.withLock { $0[key] }
    }

    public func removeContent(for key: String) {
        items.withLock { $0[key] = nil }
    }

    public func removeAllContent() {
        items.withLock { $0.removeAll() }
    }

    public func removeAllContent(withPrefix prefix: String) {
        items.withLock { $0 = $0.filter { !$0.key.hasPrefix(prefix) } }
    }
}
