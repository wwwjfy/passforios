//
//  UIAlertControllerExtension.swift
//  PassUI
//
//  Copyright © 2021 Bob Sun. All rights reserved.
//

import UIKit

public extension UIAlertController {
    class func showErrorAlert(title: String, message: String, completion: ((UIAlertAction) -> Void)? = nil) -> UIAlertController {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction.ok(handler: completion))
        return alert
    }
}
