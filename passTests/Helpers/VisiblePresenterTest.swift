//
//  VisiblePresenterTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassUI
import UIKit
import XCTest

@MainActor
final class VisiblePresenterTest: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        try await super.tearDown()
    }

    func testAPresentationBeforeTheViewAppearsWaitsForIt() throws {
        let host = UIViewController()
        let presenter = VisiblePresenter(host: host)
        let alert = UIAlertController(title: "Error", message: nil, preferredStyle: .alert)

        presenter.present(alert)
        XCTAssertNil(host.presentedViewController)

        try show(host)
        presenter.hostDidAppear()

        XCTAssertTrue(host.presentedViewController === alert)
    }

    func testAVisibleHostPresentsAtOnce() throws {
        let host = UIViewController()
        try show(host)
        let presenter = VisiblePresenter(host: host)
        let alert = UIAlertController(title: "Error", message: nil, preferredStyle: .alert)

        presenter.present(alert)

        XCTAssertTrue(host.presentedViewController === alert)
    }

    func testAppearingWithNothingPendingPresentsNothing() throws {
        let host = UIViewController()
        try show(host)

        VisiblePresenter(host: host).hostDidAppear()

        XCTAssertNil(host.presentedViewController)
    }

    func testWorkBeforeTheViewAppearsRunsOnceWhenItAppears() throws {
        let host = UIViewController()
        let presenter = VisiblePresenter(host: host)
        var runs = 0

        presenter.whenVisible { runs += 1 }
        presenter.hostDidAppear()
        XCTAssertEqual(runs, 0)

        try show(host)
        presenter.hostDidAppear()
        presenter.hostDidAppear()

        XCTAssertEqual(runs, 1)
    }

    func testWorkRunsAtOnceOnAVisibleHost() throws {
        let host = UIViewController()
        try show(host)
        var runs = 0

        VisiblePresenter(host: host).whenVisible { runs += 1 }

        XCTAssertEqual(runs, 1)
    }

    private func show(_ host: UIViewController) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        self.window = window
    }
}
