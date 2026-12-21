//
//  GlobalsTest.swift
//  passKitTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import XCTest

@testable import passKit

final class GlobalsTest: XCTestCase {
    func testSharedContainerIsAvailableInTests() {
        XCTAssertTrue(Globals.isSharedContainerAvailable)
        XCTAssertNil(Globals.startupError)
    }
}
