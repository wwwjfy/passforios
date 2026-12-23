//
//  SettingsCoordinator.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import MessageUI
import PassCore
import PassServices
import PassUI
import SafariServices
import SwiftUI
import UIKit

/// A form that reports its Save button to whoever showed it.
@MainActor
protocol SaveReporting: AnyObject {
    var onSave: (() -> Void)? { get set }
}

/// Shows the screens of the Settings tab: the settings list and the detail screens next to it, the PGP and SSH key import
/// forms, the git signature form and the screens below General and About.
@MainActor
final class SettingsCoordinator: NSObject {
    enum KeyImportForm {
        case url, armor, file
    }

    /// Screens pushed from a static table.
    enum Page {
        case aboutRepository, commitLogs, openSourceComponents, specialThanks
    }

    let splitViewController: SettingsSplitViewController
    private let environment: AppEnvironment
    var progressPresenter: ProgressPresenting = ProgressHUD.shared

    init(splitViewController: SettingsSplitViewController, environment: AppEnvironment) {
        self.splitViewController = splitViewController
        self.environment = environment
        super.init()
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

    private(set) var settings: SettingsModel?

    /// Shows the settings list, and General next to it.
    func start() {
        let settings = SettingsModel(environment: environment, progressPresenter: progressPresenter)
        settings.confirmPasscode = { [weak self] onSuccess in
            self?.confirmPasscode(then: onSuccess)
        }
        self.settings = settings
        var navigation = SettingsView.Navigation()
        navigation.showGeneral = { [weak self] in self?.showGeneralSettings() }
        navigation.showPasswordRepository = { [weak self] in self?.showGitRepositorySettings() }
        navigation.importPGPKey = { [weak self] in self?.importPGPKey(using: $0) }
        navigation.showAdvanced = { [weak self] in self?.showAdvancedSettings() }
        navigation.showAbout = { [weak self] in self?.showAbout() }
        navigation.onAppear = { [weak self] in
            self?.splitViewController.tabBarController?.delegate = self
        }
        navigationController?.setViewControllers([host { _ in SettingsView(model: settings, navigation: navigation) }], animated: false)
        (splitViewController.viewControllers.dropFirst().first as? UINavigationController)?
            .setViewControllers([makeGeneralSettings()], animated: false)
    }

    func showGeneralSettings() {
        showDetail(makeGeneralSettings())
    }

    /// Shows the git server form; after a clone the settings list shows the new server.
    func showGitRepositorySettings() {
        weak var hostingController: UIViewController?
        let model = GitRepositorySettingsModel(environment: environment, progressPresenter: progressPresenter) { willPresent in
            AlertPassphraseProvider(controller: hostingController, willPresent: willPresent)
        }
        model.onSave = { [weak self] in
            self?.settings?.refresh()
            self?.returnToSettings()
        }
        model.showSSHKeyForm = { [weak self, weak model] form in
            guard let self, let model, let hostingController else {
                return
            }
            importSSHKey(using: form, for: model, from: hostingController)
        }
        let gitRepository = host { _ in GitRepositorySettingsView(model: model) }
        hostingController = gitRepository
        showDetail(gitRepository)
    }

    func showAdvancedSettings() {
        let model = AdvancedSettingsModel(environment: environment, progressPresenter: progressPresenter)
        model.onStoreReset = { [weak self] in self?.returnToSettings() }
        showDetail(host { [weak self] source in
            AdvancedSettingsView(model: model) {
                source().map { self?.showGitSignature(from: $0, then: model.refreshGitSignature) }
            }
        })
    }

    func showAbout() {
        showDetail(host { [weak self] source in
            AboutView(open: { self?.open($0) }, show: { page in source().map { self?.show(page, from: $0) } })
        })
    }

    /// Shows a PGP key import form; the settings list imports the keys it reads.
    func importPGPKey(using form: KeyImportForm) {
        switch form {
        case .url:
            let model = PGPKeyURLImportModel(environment: environment)
            showPGPKeyForm(model, host { _ in PGPKeyURLImportView(model: model) })
        case .armor:
            let model = PGPKeyArmorImportModel(environment: environment)
            let form = host { _ in PGPKeyArmorImportView(model: model) }
            model.scanQRCode = { [weak self, weak form, weak model] keyType in
                guard let self, let form else {
                    return
                }
                scanKeyQRCode(keyType, from: form) { model?.scanned($0, as: keyType) }
            }
            showPGPKeyForm(model, form)
        case .file:
            let model = PGPKeyFileImportModel(environment: environment)
            showPGPKeyForm(model, host { _ in PGPKeyFileImportView(model: model) })
        }
    }

    /// Pushes an SSH key import form onto the git server form, which imports the key.
    func importSSHKey(using form: KeyImportForm, for gitRepository: GitRepositorySettingsModel, from source: UIViewController) {
        switch form {
        case .url:
            let model = SSHKeyURLImportModel(environment: environment)
            showSSHKeyForm(model, host { _ in SSHKeyURLImportView(model: model) }, for: gitRepository, from: source)
        case .armor:
            let model = SSHKeyArmorImportModel(environment: environment)
            let form = host { _ in SSHKeyArmorImportView(model: model) }
            model.scanQRCode = { [weak self, weak form, weak model] in
                guard let self, let form else {
                    return
                }
                scanKeyQRCode(.sshPrivate, from: form) { model?.privateKey = $0 }
            }
            showSSHKeyForm(model, form, for: gitRepository, from: source)
        case .file:
            let model = SSHKeyFileImportModel(environment: environment)
            showSSHKeyForm(model, host { _ in SSHKeyFileImportView(model: model) }, for: gitRepository, from: source)
        }
    }

    /// Pushes the git signature form onto `source`; after Save, calls `onSave` and returns to `source`.
    func showGitSignature(from source: UIViewController, then onSave: @escaping () -> Void) {
        let model = GitSignatureModel(environment: environment)
        model.onSave = { [weak source] in
            onSave()
            if let source {
                Self.return(to: source)
            }
        }
        source.show(host { _ in GitSignatureView(model: model) }, sender: source)
    }

    func show(_ page: Page, from source: UIViewController) {
        let passwordStore = environment.passwordStore
        let viewController =
            switch page {
            case .aboutRepository:
                host { [weak self] source in
                    AboutRepositoryView(model: AboutRepositoryModel(passwordStore: passwordStore)) {
                        source().map { self?.show(.commitLogs, from: $0) }
                    }
                }
            case .commitLogs:
                host { _ in CommitLogsView(model: CommitLogsModel(passwordStore: passwordStore)) }
            case .openSourceComponents:
                host { [weak self] _ in OpenSourceComponentsView { self?.open($0) } }
            case .specialThanks:
                host { [weak self] _ in SpecialThanksView { self?.open($0) } }
            }
        source.show(viewController, sender: source)
    }

    /// Opens a web page in Safari or writes an email to a `mailto:` address (copied when Mail is not set up).
    func open(_ link: URL) {
        switch link.scheme {
        case "mailto":
            let components = URLComponents(url: link, resolvingAgainstBaseURL: false)
            let recipient = components?.path ?? ""
            guard MFMailComposeViewController.canSendMail() else {
                Utils.copyToPasteboard(textToCopy: recipient)
                Utils.alert(title: "CannotOpenMail".localize(), message: "CopiedEmail".localize(recipient), controller: presenter)
                return
            }
            let mail = MFMailComposeViewController()
            mail.mailComposeDelegate = self
            mail.setToRecipients([recipient])
            mail.setSubject(components?.queryItems?.first?.value ?? "")
            mail.setMessageBody("", isHTML: false)
            presenter.present(mail, animated: true)
        case "http", "https":
            presenter.present(SFSafariViewController(url: link), animated: true)
        default:
            break
        }
    }

    /// Pushes the QR code scanner for a key onto `form`; returns to `form` with the key once all its codes are scanned.
    func scanKeyQRCode(_ keyType: ScannableKeyType, from form: UIViewController, onScanned: @escaping (String) -> Void) {
        var scanner = QRKeyScanner(keyType: keyType)
        let model = QRScannerModel { scanner.add(segment: $0).unrolled }
        model.onAccept = { [weak form, progressPresenter] _ in
            onScanned(scanner.scannedKey)
            progressPresenter.flashSuccess("Done".localize())
            if let form {
                Self.return(to: form)
            }
        }
        form.show(host { _ in QRScannerView(model: model, title: "ScanQrCode".localize()) }, sender: form)
    }

    private func showPGPKeyForm(_ form: some PGPKeyImporter & SaveReporting, _ viewController: UIViewController) {
        form.onSave = { [weak self, weak form] in
            guard let self, let form, form.isReadyToUse() else {
                return
            }
            Task { [settings] in await settings?.savePGPKey(using: form) }
            returnToSettings()
        }
        showDetail(viewController)
    }

    private func showSSHKeyForm(
        _ form: some SSHKeyImporter & SaveReporting,
        _ viewController: UIViewController,
        for gitRepository: GitRepositorySettingsModel,
        from source: UIViewController
    ) {
        form.onSave = { [weak gitRepository, weak form, weak source] in
            guard let gitRepository, let form, let source, form.isReadyToUse() else {
                return
            }
            Task { await gitRepository.importSSHKey(using: form) }
            Self.return(to: source)
        }
        source.show(viewController, sender: source)
    }

    private func makeGeneralSettings() -> UIViewController {
        let model = GeneralSettingsModel(environment: environment)
        return host { [weak self] source in
            GeneralSettingsView(model: model) { source().map { self?.show(.aboutRepository, from: $0) } }
        }
    }

    /// Hosts a SwiftUI screen; `content` gets the hosting controller, to show further screens from it.
    private func host(_ content: (_ source: @escaping () -> UIViewController?) -> some View) -> UIViewController {
        weak var hostingController: UIViewController?
        let host = UIHostingController(rootView: content { hostingController })
        hostingController = host
        return host
    }

    /// Presents on top of the Settings tab, or on top of what it already presents.
    private var presenter: UIViewController {
        var presenter: UIViewController = splitViewController
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed {
            presenter = presented
        }
        return presenter
    }

    private func showDetail(_ viewController: UIViewController) {
        let container = UINavigationController(rootViewController: viewController)
        let list = navigationController?.viewControllers.first
        splitViewController.openedDetail = container
        list?.showDetailViewController(container, sender: list)
    }

    /// Asks for the current passcode, then runs `onSuccess` once the lock is off the screen, so that it can present.
    private func confirmPasscode(then onSuccess: @escaping () -> Void) {
        let passcodeLock = PasscodeLockViewController(passcodeLock: environment.passcodeLock, passwordStore: environment.passwordStore)
        passcodeLock.successCallback = { [weak passcodeLock] in
            passcodeLock?.successCallback = nil
            passcodeLock?.dismissCompletionCallback = {
                passcodeLock?.dismissCompletionCallback = nil
                onSuccess()
            }
        }
        presenter.present(passcodeLock, animated: true)
    }

    /// Leaves a detail screen shown in place of the settings list (compact width), or replaces the one next to the list
    /// with General, so a finished form or stale values don't stay on screen.
    private func returnToSettings() {
        if splitViewController.isCollapsed {
            navigationController?.popToRootViewController(animated: true)
        } else {
            showGeneralSettings()
            splitViewController.openedDetail = nil
        }
    }

    private static func `return`(to viewController: UIViewController) {
        viewController.navigationController?.popToViewController(viewController, animated: true)
    }
}

extension SettingsCoordinator: @MainActor UITabBarControllerDelegate {
    /// Selecting a tab leaves the screen shown in place of the settings list.
    func tabBarController(_: UITabBarController, didSelect _: UIViewController) {
        navigationController?.popViewController(animated: true)
    }
}

extension SettingsCoordinator: @MainActor MFMailComposeViewControllerDelegate {
    func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith _: MFMailComposeResult, error _: Error?) {
        controller.dismiss(animated: true)
    }
}
