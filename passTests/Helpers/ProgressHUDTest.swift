//
//  ProgressHUDTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import UIKit
import XCTest

@testable import Pass

@MainActor
final class ProgressHUDTest: XCTestCase {
    private var window: UIWindow!
    private var button: UIButton!
    private var announcements: [String] = []
    private var hud: ProgressHUD!

    private var overlay: ProgressHUDView? {
        window.subviews.compactMap { $0 as? ProgressHUDView }.first
    }

    override func setUp() async throws {
        try await super.setUp()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.isHidden = false
        button = UIButton(frame: window.bounds)
        window.addSubview(button)
        announcements = []
        hud = ProgressHUD(window: { [unowned self] in window }, postAccessibility: { [unowned self] notification, status in
            if notification == .announcement {
                announcements.append(status ?? "")
            }
        })
    }

    override func tearDown() async throws {
        await dismiss()
        window.isHidden = true
        window = nil
        button = nil
        hud = nil
        try await super.tearDown()
    }

    func testShowsIndicatorsAndStatus() throws {
        hud.setAppearance(.light)

        hud.show(status: "Loading")
        let overlay = try XCTUnwrap(overlay)
        XCTAssertEqual(overlay.status, "Loading")
        XCTAssertTrue(try XCTUnwrap(visible(UIActivityIndicatorView.self)).isAnimating)

        hud.showProgress(0.5, status: "Half")
        XCTAssertEqual(overlay.status, "Half")
        XCTAssertNil(visible(UIActivityIndicatorView.self))
        XCTAssertNil(visible(UIImageView.self))

        hud.showSuccess(status: "Done")
        XCTAssertEqual(visible(UIImageView.self)?.image, UIImage(systemName: "checkmark"))

        hud.showError(status: "Failed")
        XCTAssertEqual(visible(UIImageView.self)?.image, UIImage(systemName: "xmark"))
        XCTAssertEqual(window.subviews.filter { $0 is ProgressHUDView }.count, 1)
    }

    func testPanelGrowsWithTheStatus() throws {
        hud.showSuccess(status: "Ok")
        let panel = try XCTUnwrap(overlay).panel
        XCTAssertEqual(panel.bounds.size, CGSize(width: 150, height: 100))

        hud.showError(status: String(repeating: "A long error message. ", count: 10))
        XCTAssertGreaterThan(panel.bounds.width, 150)
        XCTAssertLessThanOrEqual(panel.bounds.width, 224)
        XCTAssertGreaterThan(panel.bounds.height, 100)
    }

    func testBlocksTouchesWhetherOrNotAnAppearanceIsSet() throws {
        let center = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
        let corner = CGPoint(x: 20, y: 20)

        hud.show(status: "Loading")
        try assertBlocks([center, corner])
        XCTAssertTrue(try XCTUnwrap(overlay).accessibilityViewIsModal)

        hud.setAppearance(.dark)
        hud.show(status: "Loading")
        try assertBlocks([center, corner])
    }

    func testDismissUnblocksAndRunsCompletion() async {
        hud.setAppearance(.light)
        hud.show(status: "Loading")

        await dismiss()

        XCTAssertNil(overlay)
        XCTAssertIdentical(window.hitTest(window.center, with: nil), button)
    }

    func testDismissRunsCompletionWhenNothingIsShown() async {
        await dismiss()

        XCTAssertNil(overlay)
    }

    func testShowDuringFadeOutKeepsTheHUD() async throws {
        hud.show(status: "First")
        hud.dismiss { XCTFail("The HUD was shown again") }
        hud.show(status: "Second")

        try await Task.sleep(for: .milliseconds(500))

        XCTAssertEqual(overlay?.status, "Second")
    }

    func testFlashDisappearsByItself() async throws {
        hud.flashSuccess("Done")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNotNil(overlay)

        try await Task.sleep(for: .milliseconds(1500))
        XCTAssertNil(overlay)
    }

    func testDelayedDismissalAlsoHidesLateProgress() async throws {
        hud.flashSuccess("Done")
        hud.showProgress(1, status: "Late")

        try await Task.sleep(for: .seconds(2))

        XCTAssertNil(overlay)
    }

    func testResultsAreDismissedAutomaticallyWithinADurationThatFitsTheText() async throws {
        XCTAssertEqual(ProgressHUD.displayDuration(for: "Done"), 5)
        XCTAssertEqual(ProgressHUD.displayDuration(for: String(repeating: "a", count: 100)), 6.5, accuracy: 0.001)

        hud.showSuccess(status: "Done")
        try await Task.sleep(for: .seconds(6))

        XCTAssertNil(overlay)
    }

    func testShowCancelsTheAutomaticDismissal() async throws {
        hud.showSuccess(status: "Done")
        hud.show(status: "Loading")

        try await Task.sleep(for: .seconds(6))

        XCTAssertEqual(overlay?.status, "Loading")
    }

    func testVoiceOver() async throws {
        hud.setAppearance(.light)
        hud.showSuccess(status: "Password Copied\nCounter Updated")
        try await Task.sleep(for: .milliseconds(500))

        let overlay = try XCTUnwrap(overlay)
        XCTAssertTrue(overlay.accessibilityViewIsModal)
        let elements = overlay.subviews.filter(\.isAccessibilityElement)
        XCTAssertEqual(elements.map(\.accessibilityLabel), ["Password Copied Counter Updated"])
        XCTAssertEqual(elements.first?.frame, overlay.bounds)

        hud.showProgress(0.1, status: "Pulling")
        XCTAssertEqual(announcements, ["Password Copied\nCounter Updated", "Pulling"])
    }

    private func assertBlocks(_ points: [CGPoint], file: StaticString = #filePath, line: UInt = #line) throws {
        let overlay = try XCTUnwrap(overlay, file: file, line: line)
        for point in points {
            let hit = try XCTUnwrap(window.hitTest(point, with: nil), file: file, line: line)
            XCTAssertTrue(hit.isDescendant(of: overlay), file: file, line: line)
        }
    }

    private func dismiss() async {
        await withCheckedContinuation { continuation in
            hud.dismiss { continuation.resume() }
        }
    }

    /// The view of the given type that the HUD currently shows.
    private func visible<View: UIView>(_: View.Type) -> View? {
        func find(in view: UIView) -> View? {
            guard !view.isHidden else {
                return nil
            }
            return view as? View ?? view.subviews.lazy.compactMap(find).first
        }
        return overlay.flatMap(find)
    }
}
