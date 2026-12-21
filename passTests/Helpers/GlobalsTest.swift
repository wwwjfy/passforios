//
//  GlobalsTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassStorage
import XCTest

final class GlobalsTest: XCTestCase {
    func testSharedContainerIsAvailableInTests() {
        XCTAssertTrue(Globals.isSharedContainerAvailable)
        XCTAssertNil(Globals.startupError)
    }
}
