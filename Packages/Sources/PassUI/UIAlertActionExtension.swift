//
//  UIAlertActionExtension.swift
//  PassUI
//
//  Created by Sun, Mingshen on 4/17/20.
//  Copyright © 2020 Bob Sun. All rights reserved.
//

import PassCore
import PassCrypto
import UIKit

public extension UIAlertAction {
    static func cancelAndPopView(controller: UIViewController, then: (@MainActor () -> Void)? = nil) -> UIAlertAction {
        cancel { _ in
            controller.navigationController?.popViewController(animated: true)
            then?()
        }
    }

    static func cancel(title: String = "Cancel".localize(), handler: ((UIAlertAction) -> Void)? = nil) -> UIAlertAction {
        UIAlertAction(title: title, style: .cancel, handler: handler)
    }

    static func dismiss(handler: ((UIAlertAction) -> Void)? = nil) -> UIAlertAction {
        cancel(title: "Dismiss".localize(), handler: handler)
    }

    static func ok(handler: ((UIAlertAction) -> Void)? = nil) -> UIAlertAction {
        UIAlertAction(title: "Ok".localize(), style: .default, handler: handler)
    }

    static func selectKey(
        controller: UIViewController,
        pgpAgent: PGPAgent,
        onCancel: (@MainActor () -> Void)? = nil,
        handler: ((UIAlertAction) -> Void)?
    ) -> UIAlertAction {
        UIAlertAction(title: "Select Key", style: .default) { _ in
            Task {
                let selectKeyAlert = UIAlertController(title: "Select from imported keys", message: nil, preferredStyle: .actionSheet)
                for keyID in await (try? pgpAgent.getShortKeyID()) ?? [] {
                    let action = UIAlertAction(title: keyID, style: .default, handler: handler)
                    selectKeyAlert.addAction(action)
                }
                selectKeyAlert.addAction(Self.cancelAndPopView(controller: controller, then: onCancel))
                if controller.traitCollection.userInterfaceIdiom == .pad {
                    selectKeyAlert.popoverPresentationController?.anchorAtCenter(of: controller.view)
                }
                controller.present(selectKeyAlert, animated: true, completion: nil)
            }
        }
    }
}

public extension UIPopoverPresentationController {
    /// Shows the popover in the middle of `view`, without an arrow. An action sheet on iPad crashes without an anchor.
    func anchorAtCenter(of view: UIView) {
        sourceView = view
        sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        permittedArrowDirections = []
    }
}
