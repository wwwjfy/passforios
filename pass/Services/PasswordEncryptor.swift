//
//  PasswordEncryptor.swift
//  pass
//
//  Created by Mingshen Sun on 17/1/2021.
//  Copyright © 2021 Bob Sun. All rights reserved.
//

import PassCore
import PassServices
import PassUI
import UIKit

@MainActor
func encryptPassword(
    in controller: UIViewController,
    with password: Password,
    environment: AppEnvironment,
    keyID: String? = nil,
    completion: @escaping @MainActor (_ isAdded: Bool) -> Void
) {
    Task {
        do {
            _ = try await environment.passwordStore.add(password: password, keyID: keyID)
            completion(true)
        } catch let AppError.pgpPublicKeyNotFound(keyID: key) {
            let alert = UIAlertController(title: "Cannot Encrypt Password", message: AppError.pgpPublicKeyNotFound(keyID: key).localizedDescription, preferredStyle: .alert)
            alert.addAction(UIAlertAction.cancelAndPopView(controller: controller))
            let selectKey = UIAlertAction.selectKey(controller: controller, pgpAgent: environment.pgpAgent) { action in
                encryptPassword(in: controller, with: password, environment: environment, keyID: action.title, completion: completion)
            }
            alert.addAction(selectKey)

            controller.present(alert, animated: true)
        } catch {
            Utils.alert(title: "Error".localize(), message: error.localizedDescription, controller: controller, completion: nil)
            completion(false)
        }
    }
}
