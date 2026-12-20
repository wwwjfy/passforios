//
//  SVProgressHUDPresenter.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import SVProgressHUD
import UIKit

/// `ProgressPresenting` backed by the app-wide SVProgressHUD overlay. The only file that imports SVProgressHUD.
struct SVProgressHUDPresenter: ProgressPresenting {
    static func configureDefaults() {
        SVProgressHUD.setMinimumSize(CGSize(width: 150, height: 100))
    }

    func setAppearance(_ appearance: ProgressAppearance) {
        SVProgressHUD.setDefaultMaskType(.black)
        switch appearance {
        case .light:
            SVProgressHUD.setDefaultStyle(.light)
        case .dark:
            SVProgressHUD.setDefaultStyle(.dark)
        }
    }

    func show(status: String) {
        SVProgressHUD.show(withStatus: status)
    }

    func showProgress(_ progress: Float, status: String) {
        SVProgressHUD.showProgress(progress, status: status)
    }

    func showSuccess(status: String) {
        SVProgressHUD.showSuccess(withStatus: status)
    }

    func showError(status: String) {
        SVProgressHUD.showError(withStatus: status)
    }

    func dismiss(after delay: TimeInterval, completion: (() -> Void)?) {
        SVProgressHUD.dismiss(withDelay: delay, completion: completion)
    }
}
