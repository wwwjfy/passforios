//
//  GlobalsTest.swift
//  passKitTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import CoreData
import XCTest

@testable import passKit

final class GlobalsTest: XCTestCase {
    func testSharedContainerIsAvailableInTests() {
        XCTAssertTrue(Globals.isSharedContainerAvailable)
        XCTAssertNil(Globals.startupError)
    }

    func testResolveSharedContainerURLUsesAppGroupContainer() {
        let appGroupURL = URL(fileURLWithPath: "/tmp/app-group", isDirectory: true)

        XCTAssertEqual(Globals.resolveSharedContainerURL(appGroupURL), appGroupURL)
    }

    func testResolveSharedContainerURLFallsBackToTemporaryDirectory() {
        let url = Globals.resolveSharedContainerURL(nil)

        XCTAssertEqual(url.deletingLastPathComponent().standardizedFileURL, FileManager.default.temporaryDirectory.standardizedFileURL)
        XCTAssertEqual(url.lastPathComponent, Globals.groupIdentifier)
    }

    func testStartupError() {
        let model = NSManagedObjectModel()

        XCTAssertNil(Globals.startupError(isSharedContainerAvailable: true, model: model))
        XCTAssertEqual(Globals.startupError(isSharedContainerAvailable: false, model: model), .sharedContainerUnavailable)
        XCTAssertEqual(Globals.startupError(isSharedContainerAvailable: true, model: nil), .dataModelUnavailable)
        XCTAssertEqual(Globals.startupError(isSharedContainerAvailable: false, model: nil), .sharedContainerUnavailable)
    }
}
