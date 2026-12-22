//
//  SettingsCoordinator.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassServices
import UIKit

/// A screen of the Settings tab that asks the coordinator to show other screens.
@MainActor
protocol SettingsCoordinated: AnyObject {
    var coordinator: SettingsCoordinator? { get set }
}

/// A form that reports its Save button to whoever showed it.
@MainActor
protocol SaveReporting: AnyObject {
    var onSave: (() -> Void)? { get set }
}

/// Shows the screens of the Settings tab: the detail screens next to the settings list, the PGP and SSH key import
/// forms, the git signature form and the screens below General and About.
@MainActor
final class SettingsCoordinator {
    enum KeyImportForm {
        case url, armor, file
    }

    /// Screens pushed from a static table.
    enum Page: String {
        case aboutRepository, commitLogs, openSourceComponents, specialThanks
    }

    let splitViewController: UISplitViewController
    private let environment: AppEnvironment
    private let storyboard: UIStoryboard

    init(splitViewController: UISplitViewController, environment: AppEnvironment, storyboard: UIStoryboard = UIStoryboard(name: "Main", bundle: nil)) {
        self.splitViewController = splitViewController
        self.environment = environment
        self.storyboard = storyboard
    }

    /// Finds the Settings tab's split view controller among the children of `rootViewController`.
    convenience init?(settingsTabIn rootViewController: UIViewController, environment: AppEnvironment) {
        let splitViewController = rootViewController.children
            .compactMap { $0 as? SettingsSplitViewController }
            .first
        guard let splitViewController else {
            return nil
        }
        self.init(splitViewController: splitViewController, environment: environment)
    }

    /// The navigation controller of the settings list.
    var navigationController: UINavigationController? {
        splitViewController.viewControllers.first as? UINavigationController
    }

    private var settings: SettingsTableViewController? {
        navigationController?.viewControllers.first as? SettingsTableViewController
    }

    /// Takes over the screens the storyboard already built: the settings list and the first detail screen.
    func start() {
        Self.descendants(of: splitViewController)
            .compactMap { $0 as? SettingsCoordinated }
            .forEach { $0.coordinator = self }
    }

    func showGeneralSettings() {
        showDetail(instantiate("generalSettings"))
    }

    /// Shows the git server form; after a clone the settings list shows the new server.
    func showGitRepositorySettings() {
        let gitRepository: GitRepositorySettingsTableViewController = instantiate("gitRepositorySettings")
        gitRepository.onSave = { [weak self] in
            self?.settings?.showGitServer()
            self?.returnToSettings()
        }
        showDetail(gitRepository)
    }

    func showAdvancedSettings() {
        showDetail(instantiate("advancedSettings"))
    }

    func showAbout() {
        showDetail(instantiate("about"))
    }

    /// Shows a PGP key import form; the settings list imports the keys it reads.
    func importPGPKey(using form: KeyImportForm) {
        switch form {
        case .url:
            showPGPKeyForm(instantiate("pgpKeyURLImport") as PGPKeyURLImportTableViewController)
        case .armor:
            showPGPKeyForm(instantiate("pgpKeyArmorImport") as PGPKeyArmorImportTableViewController)
        case .file:
            showPGPKeyForm(instantiate("pgpKeyFileImport") as PGPKeyFileImportTableViewController)
        }
    }

    /// Pushes an SSH key import form onto the git server form, which imports the key.
    func importSSHKey(using form: KeyImportForm, for gitRepository: GitRepositorySettingsTableViewController) {
        switch form {
        case .url:
            showSSHKeyForm(instantiate("sshKeyURLImport") as SSHKeyURLImportTableViewController, for: gitRepository)
        case .armor:
            showSSHKeyForm(instantiate("sshKeyArmorImport") as SSHKeyArmorImportTableViewController, for: gitRepository)
        case .file:
            showSSHKeyForm(instantiate("sshKeyFileImport") as SSHKeyFileImportTableViewController, for: gitRepository)
        }
    }

    /// Pushes the git signature form; `advanced` saves what it holds.
    func showGitSignature(from advanced: AdvancedSettingsTableViewController) {
        let gitSignature: GitConfigSettingsTableViewController = instantiate("gitSignature")
        gitSignature.onSave = { [weak advanced, weak gitSignature] in
            guard let advanced, let gitSignature else {
                return
            }
            advanced.saveGitSignature(from: gitSignature)
            Self.return(to: advanced)
        }
        advanced.show(gitSignature, sender: advanced)
    }

    func show(_ page: Page, from source: UIViewController) {
        source.show(instantiate(page.rawValue), sender: source)
    }

    /// Pushes the key QR code scanner onto `form`; scanned codes go to `form`.
    func scanKeyQRCode(for form: UIViewController & QRScannerControllerDelegate) {
        let scanner: QRScannerController = instantiate("keyQRScanner")
        scanner.delegate = form
        form.show(scanner, sender: form)
    }

    private func showPGPKeyForm(_ form: some UIViewController & PGPKeyImporter & SaveReporting) {
        form.onSave = { [weak self, weak form] in
            guard let self, let form, form.isReadyToUse() else {
                return
            }
            settings?.savePGPKey(using: form)
            returnToSettings()
        }
        showDetail(form)
    }

    private func showSSHKeyForm(_ form: some UIViewController & SSHKeyImporter & SaveReporting, for gitRepository: GitRepositorySettingsTableViewController) {
        form.onSave = { [weak gitRepository, weak form] in
            guard let gitRepository, let form, form.isReadyToUse() else {
                return
            }
            gitRepository.importSSHKey(using: form)
            Self.return(to: gitRepository)
        }
        gitRepository.show(form, sender: gitRepository)
    }

    private func showDetail(_ viewController: UIViewController) {
        let container = UINavigationController(rootViewController: viewController)
        settings?.showDetailViewController(container, sender: settings)
    }

    /// Leaves a detail screen shown in place of the settings list (compact width); a detail screen next to the list
    /// stays.
    private func returnToSettings() {
        navigationController?.popToRootViewController(animated: true)
    }

    private static func `return`(to viewController: UIViewController) {
        viewController.navigationController?.popToViewController(viewController, animated: true)
    }

    private func instantiate<ViewController: UIViewController>(_ identifier: String) -> ViewController {
        let viewController = storyboard.instantiateViewController(withIdentifier: identifier) as! ViewController
        environment.inject(into: viewController)
        (viewController as? SettingsCoordinated)?.coordinator = self
        return viewController
    }

    private static func descendants(of viewController: UIViewController) -> [UIViewController] {
        [viewController] + viewController.children.flatMap(descendants(of:))
    }
}
