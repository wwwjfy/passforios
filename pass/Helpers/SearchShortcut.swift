//
//  SearchShortcut.swift
//  pass
//
//  Created by Mingshen Sun on 18/1/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import PassServices
import PassStorage
import UIKit

@MainActor
enum SearchShortcut {
    static func matches(_ shortcutItem: UIApplicationShortcutItem) -> Bool {
        shortcutItem.type == Globals.bundleIdentifier + ".search"
    }

    static func postSearchNotification(afterDelay delay: Duration = .milliseconds(400)) {
        Task {
            try? await Task.sleep(for: delay)
            NotificationCenter.default.post(name: .passwordSearch, object: nil)
        }
    }

    static func handle(in window: UIWindow?) {
        let tabBarController = window!.rootViewController as! UITabBarController
        tabBarController.selectedIndex = 0
        let navigationController = tabBarController.selectedViewController as! UINavigationController
        navigationController.popToRootViewController(animated: false)
        postSearchNotification()
    }
}
