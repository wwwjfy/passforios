//
//  AdvancedSettingsTableViewController.swift
//  pass
//
//  Created by Mingshen Sun on 7/2/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import AuthenticationServices
import PassCore
import PassGit
import PassServices
import PassStorage
import PassUI
import UIKit

class AdvancedSettingsTableViewController: UITableViewController, EnvironmentReceiving {
    var environment: AppEnvironment!

    @IBOutlet var encryptInASCIIArmoredTableViewCell: UITableViewCell!
    @IBOutlet var gitSignatureTableViewCell: UITableViewCell!
    @IBOutlet var eraseDataTableViewCell: UITableViewCell!
    @IBOutlet var discardChangesTableViewCell: UITableViewCell!
    @IBOutlet var clearSuggestionsTableViewCell: UITableViewCell!
    private var passwordStore: PasswordStore {
        environment.passwordStore
    }

    var progressPresenter: ProgressPresenting = SVProgressHUDPresenter()

    private lazy var encryptInASCIIArmoredSwitch: UISwitch = {
        let uiSwitch = UISwitch()
        uiSwitch.onTintColor = Colors.systemBlue
        uiSwitch.sizeToFit()
        uiSwitch.addTarget(self, action: #selector(encryptInASCIIArmoredAction), for: UIControl.Event.valueChanged)
        return uiSwitch
    }()

    override func prepare(for segue: UIStoryboardSegue, sender _: Any?) {
        environment.inject(into: segue.destination)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        encryptInASCIIArmoredSwitch.isOn = Defaults.encryptInArmored
        encryptInASCIIArmoredTableViewCell.accessoryView = encryptInASCIIArmoredSwitch
        encryptInASCIIArmoredTableViewCell.selectionStyle = .none
        setGitSignatureText()
    }

    private func setGitSignatureText() {
        let gitSignatureName = passwordStore.gitSignatureForNow?.name ?? ""
        let gitSignatureEmail = passwordStore.gitSignatureForNow?.email ?? ""
        gitSignatureTableViewCell.detailTextLabel?.font = UIFont.preferredFont(forTextStyle: .footnote)
        gitSignatureTableViewCell.detailTextLabel?.text = "\(gitSignatureName) <\(gitSignatureEmail)>"
        if Defaults.gitSignatureName == nil, Defaults.gitSignatureEmail == nil {
            gitSignatureTableViewCell.detailTextLabel?.font = UIFont.preferredFont(forTextStyle: .body)
            gitSignatureTableViewCell.detailTextLabel?.text = "NotSet".localize()
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if tableView.cellForRow(at: indexPath) == eraseDataTableViewCell {
            let alert = UIAlertController(title: "ErasePasswordStoreData?".localize(), message: "EraseExplanation.".localize(), preferredStyle: UIAlertController.Style.alert)
            alert.addAction(
                UIAlertAction(title: "ErasePasswordStoreData".localize(), style: UIAlertAction.Style.destructive) { [self] _ in
                    progressPresenter.show(status: "Erasing...".localize())
                    Task {
                        await passwordStore.erase()
                        navigationController?.popViewController(animated: true)
                        progressPresenter.flashSuccess("Done".localize())
                    }
                }
            )
            alert.addAction(UIAlertAction.dismiss())
            present(alert, animated: true, completion: nil)
        } else if tableView.cellForRow(at: indexPath) == discardChangesTableViewCell {
            let alert = UIAlertController(title: "DiscardAllLocalChanges?".localize(), message: "DiscardExplanation.".localize(), preferredStyle: UIAlertController.Style.alert)
            alert.addAction(
                UIAlertAction(title: "DiscardAllLocalChanges".localize(), style: UIAlertAction.Style.destructive) { [self] _ in
                    progressPresenter.show(status: "Resetting...".localize())
                    Task {
                        do {
                            let numberDiscarded = try await passwordStore.reset()
                            navigationController?.popViewController(animated: true)
                            progressPresenter.flashSuccess("DiscardedCommits(%d)".localize(numberDiscarded))
                        } catch {
                            Utils.alert(title: "Error".localize(), message: error.localizedDescription, controller: self, completion: nil)
                        }
                    }
                }
            )
            alert.addAction(UIAlertAction.dismiss())
            present(alert, animated: true, completion: nil)
        } else if tableView.cellForRow(at: indexPath) == clearSuggestionsTableViewCell {
            ASCredentialIdentityStore.shared.removeAllCredentialIdentities { [progressPresenter] _, error in
                if let error {
                    progressPresenter.flashError("FailedToClearQuickTypeSuggestions".localize(error))
                } else {
                    progressPresenter.flashSuccess("Done".localize())
                }
            }
        }
    }

    override func tableView(_: UITableView, heightForRowAt _: IndexPath) -> CGFloat {
        UITableView.automaticDimension
    }

    override func tableView(_: UITableView, estimatedHeightForRowAt _: IndexPath) -> CGFloat {
        UITableView.automaticDimension
    }

    @objc
    func encryptInASCIIArmoredAction(_: Any?) {
        Defaults.encryptInArmored = encryptInASCIIArmoredSwitch.isOn
    }

    @IBAction
    private func saveGitConfigSetting(segue: UIStoryboardSegue) {
        if let controller = segue.source as? GitConfigSettingsTableViewController {
            if let gitSignatureName = controller.nameTextField.text,
               let gitSignatureEmail = controller.emailTextField.text {
                Defaults.gitSignatureName = gitSignatureName.isEmpty ? nil : gitSignatureName
                Defaults.gitSignatureEmail = gitSignatureEmail.isEmpty ? nil : gitSignatureEmail
            }
            setGitSignatureText()
        }
    }
}
