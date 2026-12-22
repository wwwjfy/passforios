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

    func testInjectReachesPushedViewControllers() {
        let receiver = ReceivingViewController()
        let navigationController = UINavigationController(rootViewController: UIViewController())
        navigationController.pushViewController(receiver, animated: false)

        environment.inject(into: navigationController)

        XCTAssertTrue(receiver.environment === environment)
    }
}

private final class ReceivingViewController: UIViewController, EnvironmentReceiving {
    var environment: AppEnvironment!
}
