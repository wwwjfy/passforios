//
//  PasswordManager.swift
//  pass
//
//  Created by Mingshen Sun on 17/1/2021.
//  Copyright © 2021 Bob Sun. All rights reserved.
//

import passKit
import UIKit

class PasswordManager {
    private let viewController: UIViewController
    var progressPresenter: ProgressPresenting = SVProgressHUDPresenter()

    init(viewController: UIViewController) {
        self.viewController = viewController
    }

    func providePasswordPasteboard(with passwordPath: String) {
        decryptPassword(in: viewController, with: passwordPath) { [progressPresenter] password in
            SecurePasteboard.shared.copy(textToCopy: password.password)
            progressPresenter.setAppearance(.dark)
            progressPresenter.flashSuccess("PasswordCopiedToPasteboard.".localize())
        }
    }

    func addPassword(with password: Password) {
        encryptPassword(in: viewController, with: password) { [progressPresenter] in
            progressPresenter.setAppearance(.light)
            progressPresenter.flashSuccess("Done".localize())
        }
    }
}
