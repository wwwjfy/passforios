//
//  PasscodeLockPresenter.swift
//  PassUI
//
//  Created by Yishi Lin on 10/04/2018.
//  Copyright © 2018 Yishi Lin. All rights reserved.
//
//  Inspired by SwiftPasscodeLock created by Yanko Dimitrov.
//

import PassServices
import PassStorage
import UIKit

@MainActor
open class PasscodeLockPresenter {
    private var mainWindow: UIWindow?
    private var passcodeLockWindow: UIWindow?
    private let passcodeLock: PasscodeLock
    private let passwordStore: PasswordStore

    public init(mainWindow window: UIWindow?, passcodeLock: PasscodeLock, passwordStore: PasswordStore) {
        self.mainWindow = window
        self.passcodeLock = passcodeLock
        self.passwordStore = passwordStore
    }

    open func present(windowLevel: CGFloat?) {
        guard passcodeLock.hasPasscode else {
            return
        }

        // dismiss the original window
        dismiss()

        // new window
        mainWindow?.endEditing(true)
        if let windowScene = mainWindow?.windowScene {
            passcodeLockWindow = UIWindow(windowScene: windowScene)
        } else {
            passcodeLockWindow = UIWindow(frame: mainWindow!.frame)
        }
        moveWindowsToFront(windowLevel: windowLevel)
        passcodeLockWindow?.isHidden = false

        // new vc
        let passcodeLockVC = PasscodeLockViewController(passcodeLock: passcodeLock, passwordStore: passwordStore)
        let userDismissCompletionCallback = passcodeLockVC.dismissCompletionCallback
        passcodeLockVC.dismissCompletionCallback = { [weak self] in
            userDismissCompletionCallback?()
            self?.dismiss()
        }
        passcodeLockWindow?.rootViewController = passcodeLockVC
    }

    open func dismiss() {
        passcodeLockWindow?.isHidden = true
        passcodeLockWindow?.rootViewController = nil
    }

    private func moveWindowsToFront(windowLevel: CGFloat?) {
        let windowLevel = windowLevel ?? UIWindow.Level.normal.rawValue
        let maxWinLevel = max(windowLevel, UIWindow.Level.normal.rawValue)
        passcodeLockWindow?.windowLevel = UIWindow.Level(rawValue: maxWinLevel + 1)
    }
}
