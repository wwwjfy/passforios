//
//  AddPasswordTableViewController.swift
//  pass
//
//  Created by Mingshen Sun on 10/2/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import PassCore
import PassServices
import PassStorage
import PassUI
import UIKit

class AddPasswordTableViewController: PasswordEditorTableViewController, EnvironmentReceiving {
    var environment: AppEnvironment!

    var defaultDirPrefix = ""

    /// Called with the new password on save, or with `nil` on cancel.
    var onFinish: ((Password?) -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        tableData[0][0][PasswordEditorCellKey.content] = defaultDirPrefix
    }

    @IBAction
    private func cancel(_: Any) {
        onFinish?(nil)
    }

    @IBAction
    private func save(_: Any) {
        guard environment.pgpAgent.isPrepared else {
            let alertTitle = "CannotAddPassword".localize()
            let alertMessage = "PgpKeyNotSet.".localize()
            Utils.alert(title: alertTitle, message: alertMessage, controller: self, completion: nil)
            return
        }
        guard checkName() else {
            return
        }
        let (name, path) = getNamePath()
        let password = Password(name: name, path: path, plainText: plainText)
        self.password = password
        onFinish?(password)
    }
}
