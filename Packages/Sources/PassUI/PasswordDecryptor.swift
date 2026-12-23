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

/// Decrypts the password at `passwordPath` and calls `completion`, or `failure` once the user has dismissed the error.
/// Without user interaction, nothing is shown: a needed passphrase prompt, a key choice or an error calls `failure` at once.
@MainActor
public func decryptPassword(
    in controller: UIViewController,
    with passwordPath: String,
    environment: AppEnvironment,
    using keyID: String? = nil,
    allowsUserInteraction: Bool = true,
    completion: @escaping @MainActor (Password) -> Void,
    failure: @escaping @MainActor () -> Void = {}
) {
    // YubiKey is not supported in extension
    if environment.settings.isYubiKeyEnabled {
        guard allowsUserInteraction else {
            failure()
            return
        }
        // not immediately, because the controller may still be appearing
        Task {
            let alert = UIAlertController(title: "Error", message: "YubiKey is not supported in extension, please use the Pass app instead.", preferredStyle: .alert)
            alert.addAction(UIAlertAction.ok { _ in failure() })
            controller.present(alert, animated: true)
        }
        return
    }
    Task {
        do {
            let passphraseProvider: PassphraseProvider = allowsUserInteraction ? AlertPassphraseProvider(controller: controller) : NoPassphraseProvider()
            let decryptedPassword = try await environment.passwordStore.decrypt(path: passwordPath, passphraseProvider: passphraseProvider, keyID: keyID)
            completion(decryptedPassword)
        } catch {
            guard allowsUserInteraction else {
                failure()
                return
            }
            if case let AppError.pgpPrivateKeyNotFound(keyID: key) = error {
                let alert = UIAlertController(title: "CannotShowPassword".localize(), message: AppError.pgpPrivateKeyNotFound(keyID: key).localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction.cancelAndPopView(controller: controller, then: failure))
                let selectKey = UIAlertAction.selectKey(controller: controller, pgpAgent: environment.pgpAgent, onCancel: failure) { action in
                    decryptPassword(in: controller, with: passwordPath, environment: environment, using: action.title, completion: completion, failure: failure)
                }
                alert.addAction(selectKey)
                controller.present(alert, animated: true)
            } else {
                Utils.alert(title: "CannotCopyPassword".localize(), message: error.localizedDescription, controller: controller) { _ in failure() }
            }
        }
    }
}

/// Answers every passphrase request with `nil`, for paths that must not show UI.
private struct NoPassphraseProvider: PassphraseProvider {
    func passphrase(for _: PassphraseRequest, prefill _: String?) -> String? {
        nil
    }
}
