//
//  AppKeychainTest.swift
//  passTests
//
//  Created by Lysann Tranvouez on 9/3/26.
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassServices
import XCTest
@testable import PassStorage

final class AppKeychainTest: XCTestCase {
    private let keychain = AppKeychain()
    private let testPrefix = "test.AppKeychainTest."

    override func tearDown() {
        super.tearDown()
        keychain.removeAllContent(withPrefix: testPrefix)
    }

    private func key(_ name: String) -> String {
        "\(testPrefix)\(name)"
    }

    // MARK: - Basic round-trip

    func testAddAndGet() throws {
        try keychain.add(string: "hello", for: key("addGet"))

        XCTAssertEqual(keychain.get(for: key("addGet")), "hello")
    }

    func testGetMissingKeyReturnsNil() {
        XCTAssertNil(keychain.get(for: key("nonexistent")))
    }

    func testOverwriteValue() throws {
        try keychain.add(string: "first", for: key("overwrite"))
        try keychain.add(string: "second", for: key("overwrite"))

        XCTAssertEqual(keychain.get(for: key("overwrite")), "second")
    }

    func testAddNilRemovesValue() throws {
        try keychain.add(string: "value", for: key("addNil"))
        try keychain.add(string: nil, for: key("addNil"))

        XCTAssertNil(keychain.get(for: key("addNil")))
        XCTAssertFalse(keychain.contains(key: key("addNil")))
    }

    // MARK: - contains

    func testContainsReturnsTrueForExistingKey() throws {
        try keychain.add(string: "value", for: key("exists"))

        XCTAssertTrue(keychain.contains(key: key("exists")))
    }

    func testContainsReturnsFalseForMissingKey() {
        XCTAssertFalse(keychain.contains(key: key("missing")))
    }

    func testExistsTellsStoredFromMissingItems() throws {
        try keychain.add(string: "value", for: key("exists"))

        XCTAssertTrue(try keychain.exists(key: key("exists")))
        XCTAssertFalse(try keychain.exists(key: key("missing")))
    }

    // MARK: - removeContent

    func testRemoveContent() throws {
        try keychain.add(string: "value", for: key("remove"))
        keychain.removeContent(for: key("remove"))

        XCTAssertNil(keychain.get(for: key("remove")))
        XCTAssertFalse(keychain.contains(key: key("remove")))
    }

    func testRemoveContentForMissingKeyDoesNotThrow() {
        keychain.removeContent(for: key("neverExisted"))
        // No assertion needed — just verifying it doesn't crash
    }

    // MARK: - removeAllContent(withPrefix:)

    func testRemoveAllContentWithPrefix() throws {
        try keychain.add(string: "1", for: key("prefixA.one"))
        try keychain.add(string: "2", for: key("prefixA.two"))
        try keychain.add(string: "3", for: key("prefixB.one"))

        keychain.removeAllContent(withPrefix: key("prefixA"))

        XCTAssertNil(keychain.get(for: key("prefixA.one")))
        XCTAssertNil(keychain.get(for: key("prefixA.two")))
        XCTAssertEqual(keychain.get(for: key("prefixB.one")), "3")
    }

    func testRemoveAllContentWithPrefixNoMatches() throws {
        try keychain.add(string: "value", for: key("survivor"))

        keychain.removeAllContent(withPrefix: key("noMatch"))

        XCTAssertEqual(keychain.get(for: key("survivor")), "value")
    }

    // MARK: - Stored item compatibility

    func testStoresItemWithPinnedAttributes() throws {
        try keychain.add(string: "value", for: key("pinned"))

        let attributes = try XCTUnwrap(storedAttributes(for: key("pinned")))
        XCTAssertEqual(attributes[kSecAttrService as String] as? String, Self.service)
        XCTAssertEqual(attributes[kSecAttrAccessGroup as String] as? String, Self.accessGroup)
        XCTAssertEqual(attributes[kSecAttrAccessible as String] as? String, kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        XCTAssertEqual(attributes[kSecAttrSynchronizable as String] as? Bool, false)
        XCTAssertEqual(attributes[kSecValueData as String] as? Data, Data("value".utf8))
    }

    func testReadsItemWrittenByKeychainAccess() {
        XCTAssertEqual(addItemLikeKeychainAccess(value: "legacy", for: key("legacy")), errSecSuccess)

        XCTAssertTrue(keychain.contains(key: key("legacy")))
        XCTAssertEqual(keychain.get(for: key("legacy")), "legacy")
    }

    func testOverwritesItemWrittenByKeychainAccessInPlace() throws {
        XCTAssertEqual(addItemLikeKeychainAccess(value: "legacy", for: key("legacyOverwrite")), errSecSuccess)

        try keychain.add(string: "new", for: key("legacyOverwrite"))

        XCTAssertEqual(keychain.get(for: key("legacyOverwrite")), "new")
        let attributes = try XCTUnwrap(storedAttributes(for: key("legacyOverwrite")))
        XCTAssertEqual(attributes[kSecAttrAccessible as String] as? String, kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        XCTAssertEqual(attributes[kSecAttrSynchronizable as String] as? Bool, false)
    }

    func testRemovesItemsWrittenByKeychainAccess() {
        XCTAssertEqual(addItemLikeKeychainAccess(value: "1", for: key("legacyRemove")), errSecSuccess)
        XCTAssertEqual(addItemLikeKeychainAccess(value: "2", for: key("legacyPrefix.one")), errSecSuccess)

        keychain.removeContent(for: key("legacyRemove"))
        keychain.removeAllContent(withPrefix: key("legacyPrefix"))

        XCTAssertNil(storedAttributes(for: key("legacyRemove")))
        XCTAssertNil(storedAttributes(for: key("legacyPrefix.one")))
    }

    func testRemoveAllContentKeepsItemsOfOtherServices() throws {
        let testServiceKeychain = AppKeychain(service: "test.AppKeychainTest.service")
        defer { testServiceKeychain.removeAllContent() }
        try keychain.add(string: "app", for: key("otherService"))
        try testServiceKeychain.add(string: "1", for: key("removeAll.one"))
        try testServiceKeychain.add(string: "2", for: key("removeAll.two"))

        testServiceKeychain.removeAllContent()

        XCTAssertFalse(testServiceKeychain.contains(key: key("removeAll.one")))
        XCTAssertFalse(testServiceKeychain.contains(key: key("removeAll.two")))
        XCTAssertEqual(keychain.get(for: key("otherService")), "app")
    }

    // MARK: - Helpers

    /// Literal values on purpose: changing them would orphan every item stored by existing installs.
    private static let service = "net.wwwjfy.passforios"
    private static let accessGroup = "group.net.wwwjfy.passforios"

    /// Adds an item with the attributes KeychainAccess 4 set for
    /// `Keychain(service:accessGroup:).accessibility(.whenUnlockedThisDeviceOnly).synchronizable(false)`.
    private func addItemLikeKeychainAccess(value: String, for account: String) -> OSStatus {
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccessGroup as String: Self.accessGroup,
            kSecAttrAccount as String: account,
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecAttrSynchronizable as String: false,
        ]
        return SecItemAdd(item as CFDictionary, nil)
    }

    private func storedAttributes(for account: String) -> [String: Any]? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccessGroup as String: Self.accessGroup,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecReturnAttributes as String: true,
            kSecReturnData as String: true,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else {
            return nil
        }
        return result as? [String: Any]
    }
}
