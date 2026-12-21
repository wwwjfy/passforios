//
//  EnvironmentReceivingTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassServices
import PassStorage
import UIKit
import XCTest

@testable import Pass

@MainActor
final class EnvironmentReceivingTest: XCTestCase {
    private var environment: AppEnvironment {
        (UIApplication.shared.delegate as! AppDelegate).environment
    }

    func testInjectReachesTheStoryboardRootScreens() throws {
        let root = try XCTUnwrap(UIStoryboard(name: "Main", bundle: Bundle(for: AppDelegate.self)).instantiateInitialViewController())

        environment.inject(into: root)

        let receivers = allDescendants(of: root).compactMap { $0 as? EnvironmentReceiving }
        XCTAssertTrue(receivers.contains { $0 is PasswordNavigationViewController })
        XCTAssertTrue(receivers.contains { $0 is SettingsTableViewController })
        XCTAssertTrue(receivers.allSatisfy { $0.environment === environment })
    }

    func testInjectReachesPushedViewControllers() {
        let receiver = ReceivingViewController()
        let navigationController = UINavigationController(rootViewController: UIViewController())
        navigationController.pushViewController(receiver, animated: false)

        environment.inject(into: navigationController)

        XCTAssertTrue(receiver.environment === environment)
    }

    func testLabelCellCopiesThroughTheInjectedPasteboard() throws {
        let nib = UINib(nibName: "LabelTableViewCell", bundle: Bundle(for: LabelTableViewCell.self))
        let cell = try XCTUnwrap(nib.instantiate(withOwner: nil).first as? LabelTableViewCell)
        let pasteboard = RecordingPasteboard()
        cell.pasteboard = pasteboard
        cell.cellData = LabelTableViewCellData(title: "user", content: "alice")

        cell.copy(nil)

        XCTAssertEqual(pasteboard.copied, ["alice"])
    }

    private func allDescendants(of viewController: UIViewController) -> [UIViewController] {
        [viewController] + viewController.children.flatMap(allDescendants(of:))
    }
}

private final class ReceivingViewController: UIViewController, EnvironmentReceiving {
    var environment: AppEnvironment!
}

private final class RecordingPasteboard: Pasteboard {
    private(set) var copied: [String?] = []

    func copy(textToCopy: String?, expirationTime _: Double) {
        copied.append(textToCopy)
    }
}
