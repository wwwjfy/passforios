//
//  PasscodeLockTest.swift
//  PassStorageTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import XCTest

@testable import PassStorage

final class PasscodeLockTest: XCTestCase {
    private struct KeyStoreError: Error {}

    /// Cannot read anything, like the keychain of a locked device.
    private final class UnreadableKeyStore: KeyStore {
        func add(string _: String?, for _: String) throws {
            throw KeyStoreError()
        }

        func contains(key _: String) -> Bool { false }
        func exists(key _: String) throws -> Bool { throw KeyStoreError() }
        func get(for _: String) -> String? { nil }
        func removeContent(for _: String) {}
        func removeAllContent() {}
        func removeAllContent(withPrefix _: String) {}
    }

    func testHasAPasscodeOnlyWhileOneIsStored() {
        let lock = PasscodeLock(keyStore: InMemoryAppKeychain())
        XCTAssertFalse(lock.hasPasscode)

        lock.save(passcode: "1234")
        XCTAssertTrue(lock.hasPasscode)

        lock.delete()
        XCTAssertFalse(lock.hasPasscode)
    }

    func testAReadErrorCountsAsAPasscodeThatNothingMatches() {
        let lock = PasscodeLock(keyStore: UnreadableKeyStore())

        XCTAssertTrue(lock.hasPasscode)
        XCTAssertFalse(lock.check(passcode: ""))
        XCTAssertFalse(lock.check(passcode: "1234"))
    }
}
