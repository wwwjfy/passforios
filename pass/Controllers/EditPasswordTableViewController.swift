//
//  EditPasswordTableViewController.swift
//  pass
//
//  Created by Mingshen Sun on 12/2/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import PassCore
import PassStorage
import UIKit

class EditPasswordTableViewController: PasswordEditorTableViewController {
    var onFinish: ((PasswordsCoordinator.EditResult) -> Void)?

    @IBAction
    private func cancel(_: Any) {
        onFinish?(.cancel)
    }

    @IBAction
    private func save(_: Any) {
        guard let password, checkName() else {
            return
        }
        let editedPlainText = plainText
        let (name, path) = getNamePath()
        if password.plainText != editedPlainText || password.path != path {
            password.updatePassword(name: name, path: path, plainText: editedPlainText)
        }
        onFinish?(.save(password))
    }

    override func didConfirmDeletion() {
        onFinish?(.delete)
    }
}
