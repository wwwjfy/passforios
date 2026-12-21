//
//  UITestModeTest.swift
//  PassStorageTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import XCTest

@testable import PassStorage

final class UITestModeTest: XCTestCase {
    func testEnabledOnlyWithLaunchArgument() {
        XCTAssertTrue(UITestMode.isEnabled(arguments: ["Pass", UITestMode.launchArgument]))
        XCTAssertFalse(UITestMode.isEnabled(arguments: ["Pass"]))
        XCTAssertFalse(UITestMode.isEnabled(arguments: ["Pass", "-" + UITestMode.launchArgument]))
    }

    func testInMemoryKeychain() {
        let keychain = InMemoryAppKeychain()
        keychain.add(string: "1", for: "pgpKeyPassphrase-a")
        keychain.add(string: "2", for: "pgpKeyPassphrase-b")
        keychain.add(string: "3", for: "other")
        XCTAssertTrue(keychain.contains(key: "other"))
        XCTAssertEqual(keychain.get(for: "pgpKeyPassphrase-a"), "1")

        keychain.removeAllContent(withPrefix: "pgpKeyPassphrase-")
        XCTAssertNil(keychain.get(for: "pgpKeyPassphrase-a"))
        XCTAssertNil(keychain.get(for: "pgpKeyPassphrase-b"))
        XCTAssertEqual(keychain.get(for: "other"), "3")

        keychain.add(string: nil, for: "other")
        XCTAssertFalse(keychain.contains(key: "other"))

        keychain.add(string: "4", for: "x")
        keychain.removeContent(for: "x")
        XCTAssertNil(keychain.get(for: "x"))

        keychain.add(string: "5", for: "y")
        keychain.removeAllContent()
        XCTAssertFalse(keychain.contains(key: "y"))
    }
}
