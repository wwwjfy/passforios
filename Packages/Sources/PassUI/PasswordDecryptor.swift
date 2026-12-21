//
//  PasswordDecryptor.swift
//  PassUI
//
//  Created by Sun, Mingshen on 1/17/21.
//  Copyright © 2021 Bob Sun. All rights reserved.
//

import PassCore
import PassServices
import PassStorage
import UIKit

@MainActor
public func decryptPassword(
    in controller: UIViewController,
    with passwordPath: String,
    environment: AppEnvironment,
    using keyID: String? = nil,
    completion: @escaping @MainActor (Password) -> Void
) {
    // YubiKey is not supported in extension
    if environment.settings.isYubiKeyEnabled {
        // not immediately, because the controller may still be appearing
        Task {
            let alert = UIAlertController(title: "Error", message: "YubiKey is not supported in extension, please use the Pass app instead.", preferredStyle: .alert)
            alert.addAction(UIAlertAction.ok())
            controller.present(alert, animated: true)
        }
        return
    }
    Task {
        do {
            let passphraseProvider = AlertPassphraseProvider(controller: controller)
            let decryptedPassword = try await environment.passwordStore.decrypt(path: passwordPath, passphraseProvider: passphraseProvider, keyID: keyID)
            completion(decryptedPassword)
        } catch let AppError.pgpPrivateKeyNotFound(keyID: key) {
            let alert = UIAlertController(title: "CannotShowPassword".localize(), message: AppError.pgpPrivateKeyNotFound(keyID: key).localizedDescription, preferredStyle: .alert)
            alert.addAction(UIAlertAction.cancelAndPopView(controller: controller))
            let selectKey = UIAlertAction.selectKey(controller: controller, pgpAgent: environment.pgpAgent) { action in
                decryptPassword(in: controller, with: passwordPath, environment: environment, using: action.title, completion: completion)
            }
            alert.addAction(selectKey)

            controller.present(alert, animated: true)
        } catch {
            Utils.alert(title: "CannotCopyPassword".localize(), message: error.localizedDescription, controller: controller)
        }
    }
}
