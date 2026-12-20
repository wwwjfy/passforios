//
//  AppKeychain.swift
//  passKit
//
//  Created by Danny Moesch on 25.06.19.
//  Copyright © 2019 Bob Sun. All rights reserved.
//

import Foundation
import KeychainAccess

public class AppKeychain: KeyStore {
    public static let shared: AppKeychain = UITestMode.isEnabled ? InMemoryAppKeychain() : AppKeychain()

    private let keychain = Keychain(service: Globals.bundleIdentifier, accessGroup: Globals.groupIdentifier)
        .accessibility(.whenUnlockedThisDeviceOnly)
        .synchronizable(false)

    init() {}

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

/// Used in UI test mode so that tests never touch keychain items.
final class InMemoryAppKeychain: AppKeychain {
    private let lock = NSLock()
    private var items: [String: String] = [:]

    override func add(string: String?, for key: String) {
        lock.withLock { items[key] = string }
    }

    override func contains(key: String) -> Bool {
        lock.withLock { items[key] != nil }
    }

    override func get(for key: String) -> String? {
        lock.withLock { items[key] }
    }

    override func removeContent(for key: String) {
        lock.withLock { items[key] = nil }
    }

    override func removeAllContent() {
        lock.withLock { items.removeAll() }
    }

    override func removeAllContent(withPrefix prefix: String) {
        lock.withLock { items = items.filter { !$0.key.hasPrefix(prefix) } }
    }
}
