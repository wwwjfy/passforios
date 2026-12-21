//
//  AppDelegate.swift
//  pass
//
//  Created by Mingshen Sun on 18/1/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import PassServices
import PassStorage
import PassUI
import UIKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    /// The composition root of the app. Built on first use, so a startup error (`Globals.startupError`) never opens the
    /// store.
    private(set) lazy var environment = AppEnvironment.makeLive(pasteboard: SecurePasteboard())
    private let notificationCenterDispatcher = NotificationCenterDispatcher()

    func application(_: UIApplication, didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        SVProgressHUDPresenter.configureDefaults()
        UNUserNotificationCenter.current().delegate = notificationCenterDispatcher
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
        if Globals.startupError == nil {
            environment.persistence.save()
        }
    }
}
