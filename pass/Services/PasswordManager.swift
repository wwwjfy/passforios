//
//  PasswordManager.swift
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
class PasswordManager {
    private let viewController: UIViewController
    private let environment: AppEnvironment
    var progressPresenter: ProgressPresenting = SVProgressHUDPresenter()

    init(viewController: UIViewController, environment: AppEnvironment) {
        self.viewController = viewController
        self.environment = environment
    }

    func providePasswordPasteboard(with passwordPath: String) {
        decryptPassword(in: viewController, with: passwordPath, environment: environment) { [progressPresenter, environment] password in
            environment.pasteboard.copy(textToCopy: password.password)
            progressPresenter.setAppearance(.dark)
            progressPresenter.flashSuccess("PasswordCopiedToPasteboard.".localize())
        }
    }

    func addPassword(with password: Password) {
        encryptPassword(in: viewController, with: password, environment: environment) { [progressPresenter] in
            progressPresenter.setAppearance(.light)
            progressPresenter.flashSuccess("Done".localize())
        }
    }
}
