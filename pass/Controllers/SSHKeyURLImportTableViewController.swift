//
//  SSHKeyURLImportTableViewController.swift
//  pass
//
//  Created by Mingshen Sun on 25/1/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import PassCore
import PassServices
import PassStorage
import PassUI
import UIKit

class SSHKeyURLImportTableViewController: AutoCellHeightUITableViewController, EnvironmentReceiving {
    var environment: AppEnvironment!

    @IBOutlet var privateKeyURLTextField: UITextField!

    var sshPrivateKeyURL: URL?

    override func viewDidLoad() {
        super.viewDidLoad()
        privateKeyURLTextField.text = Defaults.gitSSHPrivateKeyURL?.absoluteString
    }

    @IBAction
    private func doneButtonTapped(_: UIButton) {
        guard let text = privateKeyURLTextField.text,
              let privateKeyURL = URL(string: text) else {
            Utils.alert(title: "CannotSave".localize(), message: "SetPrivateKeyUrl.".localize(), controller: self)
            return
        }

        if privateKeyURL.scheme?.lowercased() == "http" {
            let savePassphraseAlert = UIAlertController(title: "HttpNotSecure".localize(), message: "ReallyUseHttp?".localize(), preferredStyle: .alert)
            savePassphraseAlert.addAction(UIAlertAction(title: "No".localize(), style: .default) { _ in })
            savePassphraseAlert.addAction(
                UIAlertAction(title: "Yes".localize(), style: .destructive) { _ in
                    self.sshPrivateKeyURL = privateKeyURL
                    self.performSegue(withIdentifier: "importSSHKeySegue", sender: self)
                }
            )
            present(savePassphraseAlert, animated: true)
            return
        }
        sshPrivateKeyURL = privateKeyURL
        performSegue(withIdentifier: "importSSHKeySegue", sender: self)
    }
}

extension SSHKeyURLImportTableViewController: SSHKeyImporter {
    static let keySource = KeySource.url
    static let label = "DownloadFromUrl".localize()

    func isReadyToUse() -> Bool {
        guard let url = sshPrivateKeyURL else {
            Utils.alert(title: "CannotSave".localize(), message: "SetPrivateKeyUrl.".localize(), controller: self)
            return false
        }
        guard url.scheme == "https" || url.scheme == "http" else {
            Utils.alert(title: "CannotSave".localize(), message: "UseEitherHttpsOrHttp.".localize(), controller: self)
            return false
        }
        return true
    }

    func importKeys() async throws {
        Defaults.gitSSHPrivateKeyURL = sshPrivateKeyURL
        try await environment.keyFileManager(for: SSHKey.PRIVATE).importKey(from: Defaults.gitSSHPrivateKeyURL!)
    }
}
