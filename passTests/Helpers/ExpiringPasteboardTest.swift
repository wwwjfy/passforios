//
//  ExpiringPasteboardTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassUI
import UIKit
import XCTest

@MainActor
final class ExpiringPasteboardTest: XCTestCase {
    private let pasteboard = UIPasteboard.withUniqueName()

    override func tearDown() async throws {
        UIPasteboard.remove(withName: pasteboard.name)
        try await super.tearDown()
    }

    func testTheSystemRemovesTheTextAfterTheExpirationTime() async throws {
        ExpiringPasteboard(pasteboard: pasteboard).copy(textToCopy: "123456", expirationTime: 2)
        XCTAssertEqual(pasteboard.string, "123456")

        try await Task.sleep(for: .seconds(3))

        XCTAssertNil(pasteboard.string)
    }

    func testWithoutAnExpirationTimeTheTextStays() async throws {
        ExpiringPasteboard(pasteboard: pasteboard).copy(textToCopy: "123456", expirationTime: 0)

        try await Task.sleep(for: .seconds(1))

        XCTAssertEqual(pasteboard.string, "123456")
    }

    func testCopyingNothingReplacesTheText() {
        pasteboard.string = "old"

        ExpiringPasteboard(pasteboard: pasteboard).copy(textToCopy: nil, expirationTime: 45)

        XCTAssertNotEqual(pasteboard.string, "old")
    }
}
