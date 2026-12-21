//
//  ProgressPresentingTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import XCTest

@testable import Pass

private final class RecordingProgressPresenter: ProgressPresenting {
    enum Call: Equatable {
        case appearance(ProgressAppearance)
        case show(String)
        case progress(Float, String)
        case success(String)
        case error(String)
        case dismiss(TimeInterval, hasCompletion: Bool)
    }

    private(set) var calls: [Call] = []

    func setAppearance(_ appearance: ProgressAppearance) {
        calls.append(.appearance(appearance))
    }

    func show(status: String) {
        calls.append(.show(status))
    }

    func showProgress(_ progress: Float, status: String) {
        calls.append(.progress(progress, status))
    }

    func showSuccess(status: String) {
        calls.append(.success(status))
    }

    func showError(status: String) {
        calls.append(.error(status))
    }

    func dismiss(after delay: TimeInterval, completion: (() -> Void)?) {
        calls.append(.dismiss(delay, hasCompletion: completion != nil))
        completion?()
    }
}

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
