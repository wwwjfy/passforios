//
//  MainTabBarController.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import UIKit

/// The app's root: the Passwords tab (a navigation controller) and the Settings tab (a split view controller).
final class MainTabBarController: UITabBarController {
    init() {
        super.init(nibName: nil, bundle: nil)

        let passwords = UINavigationController()
        passwords.navigationBar.prefersLargeTitles = true
        passwords.tabBarItem = Self.tabBarItem(title: "Passwords", imageName: "Lock")

        let settingsList = UINavigationController()
        settingsList.navigationBar.prefersLargeTitles = true
        let settings = SettingsSplitViewController()
        settings.viewControllers = [settingsList, UINavigationController()]
        settings.tabBarItem = Self.tabBarItem(title: "Settings", imageName: "Settings")

        tabBar.backgroundColor = .clear
        tabBar.standardAppearance = UITabBarAppearance()
        tabBar.scrollEdgeAppearance = UITabBarAppearance()
        viewControllers = [passwords, settings]
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func tabBarItem(title: String, imageName: String) -> UITabBarItem {
        let image = UIImage(named: imageName)
        return UITabBarItem(title: title.localize(), image: image, selectedImage: image)
    }
}
