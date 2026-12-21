//
//  GitTypesTest.swift
//  PassGitTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import XCTest

@testable import PassGit

final class GitTypesTest: XCTestCase {
    func testTransferProgressFraction() {
        XCTAssertEqual(GitTransferProgress(receivedObjects: 5, indexedObjects: 0, totalObjects: 20, receivedBytes: 0).receivedFraction, 0.25)
        XCTAssertEqual(GitTransferProgress(receivedObjects: 0, indexedObjects: 0, totalObjects: 0, receivedBytes: 0).receivedFraction, 0)
    }

    func testPushProgressFraction() {
        XCTAssertEqual(GitPushProgress(current: 3, total: 4, bytes: 0).fractionCompleted, 0.75)
        XCTAssertEqual(GitPushProgress(current: 0, total: 0, bytes: 0).fractionCompleted, 0)
    }

    func testCheckoutProgressFraction() {
        XCTAssertEqual(GitCheckoutProgress(path: "a", completedSteps: 1, totalSteps: 2).fractionCompleted, 0.5)
        XCTAssertEqual(GitCheckoutProgress(path: nil, completedSteps: 0, totalSteps: 0).fractionCompleted, 0)
    }
}
