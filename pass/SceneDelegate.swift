//
//  SceneDelegate.swift
//  pass
//
//  Created by Tony Wang on 6/10/2026.
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import passKit
import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    lazy var passcodeLockPresenter = PasscodeLockPresenter(mainWindow: window)

    func scene(_: UIScene, willConnectTo _: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        // window is created from the scene's storyboard before this is called
        presentPasscodeLock()
        if let shortcutItem = connectionOptions.shortcutItem, SearchShortcut.matches(shortcutItem) {
            SearchShortcut.postSearchNotification()
        }
    }

    func windowScene(_: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        guard SearchShortcut.matches(shortcutItem) else {
            completionHandler(false)
            return
        }
        SearchShortcut.handle(in: window)
        completionHandler(true)
    }

    func sceneWillResignActive(_: UIScene) {
        window?.showPrivacyCover()
        PersistenceController.shared.save()
    }

    func sceneWillEnterForeground(_: UIScene) {
        presentPasscodeLock()
    }

    func sceneDidBecomeActive(_: UIScene) {
        window?.hidePrivacyCover()
    }

    private func presentPasscodeLock() {
        passcodeLockPresenter.present(windowLevel: window?.windowScene?.windows.last?.windowLevel.rawValue)
    }
}
