//
//  PasscodeExtensionDisplay.swift
//  PassUI
//
//  Created by Yishi Lin on 14/6/17.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import PassServices
import PassStorage
import UIKit

@MainActor
public class PasscodeExtensionDisplay {
    private let passcodeLockVC: PasscodeLockViewControllerForExtension
    private let passcodeLock: PasscodeLock

    public init(extensionContext: NSExtensionContext, environment: AppEnvironment) {
        self.passcodeLock = environment.passcodeLock
        self.passcodeLockVC = PasscodeLockViewControllerForExtension(
            extensionContext: extensionContext,
            passcodeLock: environment.passcodeLock,
            passwordStore: environment.passwordStore
        )
        passcodeLockVC.setCancellable(true)
    }

    // present the passcode lock view if passcode is set and the view controller is not presented
    public func presentPasscodeLockIfNeeded(_ sender: UIViewController, before: (() -> Void)? = nil, after: (() -> Void)? = nil) {
        if passcodeLock.hasPasscode {
            before?()
            passcodeLockVC.successCallback = after
            presentPasscodeLock(from: sender)
        } else {
            after?()
        }
    }

    /// Presents the passcode lock and runs `work` once, after a successful unlock and once the lock is off the screen, so
    /// that `work` can present on `sender`.
    public func presentPasscodeLock(_ sender: UIViewController, afterDismissal work: @escaping () -> Void) {
        passcodeLockVC.successCallback = { [weak passcodeLockVC] in
            passcodeLockVC?.successCallback = nil
            passcodeLockVC?.dismissCompletionCallback = {
                passcodeLockVC?.dismissCompletionCallback = nil
                work()
            }
        }
        presentPasscodeLock(from: sender)
    }

    private func presentPasscodeLock(from sender: UIViewController) {
        passcodeLockVC.modalPresentationStyle = .fullScreen
        sender.parent?.present(passcodeLockVC, animated: false)
    }
}
