//
//  ProgressPresentingTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import XCTest

@testable import Pass

@MainActor
final class ProgressPresentingTest: XCTestCase {
    private let presenter = RecordingProgressPresenter()

    func testFlashSuccessDismissesAfterOneSecond() {
        presenter.flashSuccess("Done")

        XCTAssertEqual(presenter.calls, [.success("Done"), .dismiss(1, hasCompletion: false)])
    }

    func testFlashErrorDismissesAfterOneSecond() {
        presenter.flashError("Failed")

        XCTAssertEqual(presenter.calls, [.error("Failed"), .dismiss(1, hasCompletion: false)])
    }

    func testDismissDefaultsToNoDelay() {
        presenter.dismiss()

        XCTAssertEqual(presenter.calls, [.dismiss(0, hasCompletion: false)])
    }

    func testDismissRunsCompletion() {
        var completed = false

        presenter.dismiss { completed = true }

        XCTAssertTrue(completed)
        XCTAssertEqual(presenter.calls, [.dismiss(0, hasCompletion: true)])
    }
}
