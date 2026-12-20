//
//  AppDelegate.swift
//  pass
//
//  Created by Mingshen Sun on 18/1/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import passKit
import SVProgressHUD
import UIKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_: UIApplication, didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        do {
            try UITestMode.prepare()
        } catch {
            fatalError("UI test mode setup failed: \(error)")
        }
        SVProgressHUD.setMinimumSize(CGSize(width: 150, height: 100))
        UNUserNotificationCenter.current().delegate = NotificationCenterDispatcher.shared
        return true
    }

    func application(_: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        if window?.rootViewController is PasscodeLockViewController, let bounds = window?.windowScene?.screen.bounds {
            window?.frame = bounds
        }
        return .all
    }

    func applicationWillTerminate(_: UIApplication) {
        // Called when the application is about to terminate. Save data if appropriate. See also applicationDidEnterBackground:.
        // Saves changes in the application's managed object context before the application terminates.
        PersistenceController.shared.save()
    }
}
