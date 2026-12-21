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

    override func viewDidLoad() {
        super.viewDidLoad()
        tableData[0][0][PasswordEditorCellKey.content] = defaultDirPrefix
    }

    override func shouldPerformSegue(withIdentifier identifier: String, sender _: Any?) -> Bool {
        if identifier == "saveAddPasswordSegue" {
            // check PGP key
            guard environment.pgpAgent.isPrepared else {
                let alertTitle = "CannotAddPassword".localize()
                let alertMessage = "PgpKeyNotSet.".localize()
                Utils.alert(title: alertTitle, message: alertMessage, controller: self, completion: nil)
                return false
            }

            // check name
            guard checkName() else {
                return false
            }
        }
        return true
    }

    @IBAction
    private func cancel(_: Any) {
        navigationController?.popViewController(animated: true)
    }

    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        super.prepare(for: segue, sender: sender)
        if segue.identifier == "saveAddPasswordSegue" {
            let (name, path) = getNamePath()
            password = Password(name: name, path: path, plainText: plainText)
        }
    }
}
