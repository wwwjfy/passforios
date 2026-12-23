//
//  AppKeychain.swift
//  PassStorage
//
//  Created by Danny Moesch on 25.06.19.
//  Copyright © 2019 Bob Sun. All rights reserved.
//

import Foundation
import Security
import Synchronization

/// Generic password items in the shared access group, readable by the app and its extensions.
///
/// The query and attributes match what KeychainAccess 4 used (`Keychain(service:accessGroup:)`,
/// `.accessibility(.whenUnlockedThisDeviceOnly)`, `.synchronizable(false)`) so that items stored by earlier versions
/// stay readable. Lookups match any `kSecAttrSynchronizable` value, as KeychainAccess did.
public final class AppKeychain: KeyStore {
    private let service: String
    private let accessGroup = Globals.groupIdentifier

    public convenience init() {
        self.init(service: Globals.bundleIdentifier)
    }

    /// For tests that must not touch the app's items.
    init(service: String) {
        self.service = service
    }

    public func add(string: String?, for key: String) throws {
        guard let string else {
            removeContent(for: key)
            return
        }
        let attributes: [String: Any] = [
            kSecValueData as String: Data(string.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecAttrSynchronizable as String: false,
        ]
        var status = SecItemUpdate(query(for: key) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query(for: key)
            item.merge(attributes) { _, new in new }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    public func contains(key: String) -> Bool {
        (try? exists(key: key)) ?? false
    }

    public func exists(key: String) throws -> Bool {
        let status = SecItemCopyMatching(query(for: key) as CFDictionary, nil)
        switch status {
        case errSecSuccess:
            return true
        case errSecItemNotFound:
            return false
        default:
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    public func get(for key: String) -> String? {
        var query = query(for: key)
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnData as String] = true
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    public func removeContent(for key: String) {
        SecItemDelete(query(for: key) as CFDictionary)
    }

    public func removeAllContent() {
        SecItemDelete(query() as CFDictionary)
    }

    public func removeAllContent(withPrefix prefix: String) {
        allKeys()
            .filter { $0.hasPrefix(prefix) }
            .forEach(removeContent(for:))
    }

    private func allKeys() -> [String] {
        var query = query()
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        query[kSecReturnAttributes as String] = true
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let items = result as? [[String: Any]] else {
            return []
        }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }
    }

    private func query(for key: String? = nil) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccessGroup as String: accessGroup,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
        ]
        if let key {
            query[kSecAttrAccount as String] = key
        }
        return query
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
        exists(key: key)
    }

    public func exists(key: String) -> Bool {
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
