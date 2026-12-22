//
//  MainTabBarControllerTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import UIKit
import XCTest

@testable import Pass

@MainActor
final class MainTabBarControllerTest: XCTestCase {
    func testHasThePasswordsAndSettingsTabs() throws {
        let root = MainTabBarController()

        let tabs = try XCTUnwrap(root.viewControllers)
        XCTAssertEqual(tabs.count, 2)
        let passwords = try XCTUnwrap(tabs[0] as? UINavigationController)
        XCTAssertTrue(passwords.navigationBar.prefersLargeTitles)
        XCTAssertEqual(passwords.tabBarItem.title, "Passwords")
        XCTAssertNotNil(passwords.tabBarItem.image)

        let settings = try XCTUnwrap(tabs[1] as? SettingsSplitViewController)
        XCTAssertEqual(settings.tabBarItem.title, "Settings")
        XCTAssertNotNil(settings.tabBarItem.image)
        XCTAssertEqual(settings.viewControllers.count, 2)
        let list = try XCTUnwrap(settings.viewControllers.first as? UINavigationController)
        XCTAssertTrue(list.navigationBar.prefersLargeTitles)
        XCTAssertTrue(settings.viewControllers.last is UINavigationController)
    }

    func testTabBarKeepsItsBackgroundAtTheScrollEdge() {
        let root = MainTabBarController()

        XCTAssertNotNil(root.tabBar.scrollEdgeAppearance)
    }
}
