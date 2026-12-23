//
//  CredentialProviderViewController.swift
//  passAutoFillExtension
//
//  Created by Yishi Lin on 2018/9/24.
//  Copyright © 2018 Bob Sun. All rights reserved.
//

import AuthenticationServices
import PassCore
import PassGit
import PassServices
import PassStorage
import PassUI
import UIKit

class CredentialProviderViewController: ASCredentialProviderViewController {
    /// The composition root of the extension: one per process, built only after checking `Globals.startupError`.
    private static let environment = AppEnvironment.makeLive(pasteboard: ExpiringPasteboard())

    private var environment: AppEnvironment {
        Self.environment
    }

    private lazy var passcodelock: PasscodeExtensionDisplay = { [unowned self] in
        PasscodeExtensionDisplay(extensionContext: extensionContext, environment: environment)
    }()

    private lazy var passwordsViewController: PasswordsViewController = (children.first as! UINavigationController).viewControllers.first as! PasswordsViewController

    private lazy var credentialProvider: CredentialProvider = { [unowned self] in
        CredentialProvider(
            viewController: self,
            extensionContext: extensionContext,
            decrypt: { [environment] in
                decryptPassword(in: $0, with: $1, environment: environment, allowsUserInteraction: $2, completion: $3, failure: $4)
            },
            afterDecryption: { [environment] in
                NotificationCenterDispatcher.showOTPNotification(password: $0, settings: environment.settings, pasteboard: environment.pasteboard)
            }
        )
    }()

    private lazy var visiblePresenter = VisiblePresenter(host: self)

    private lazy var passwordsTableEntries = environment.passwordStore.fetchPasswordEntityCoreData(withDir: false)
        .map(PasswordTableEntry.init)

    override func viewDidLoad() {
        super.viewDidLoad()
        passwordsViewController.dataSource = PasswordsTableDataSource(entries: Globals.startupError == nil ? passwordsTableEntries : [])
        passwordsViewController.selectionDelegate = self
        passwordsViewController.navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel,
            target: self,
            action: #selector(cancel)
        )
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        visiblePresenter.hostDidAppear()
    }

    override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
        if let error = Globals.startupError {
            showStartupError(error)
            return
        }
        passcodelock.presentPasscodeLockIfNeeded(self) {
            self.view.isHidden = true
        } after: { [unowned self] in
            view.isHidden = false
            credentialProvider.identifier = serviceIdentifiers.first
            let url = serviceIdentifiers.first
                .map(\.identifier)
                .flatMap(URL.init)
            passwordsViewController.navigationItem.prompt = url?.host
            passwordsViewController.showPasswordsWithSuggestion(matching: url?.host ?? "")
        }
    }

    override func provideCredentialWithoutUserInteraction(for credentialIdentity: ASPasswordCredentialIdentity) {
        if Globals.startupError != nil {
            extensionContext.cancelRequest(withError: NSError(domain: ASExtensionErrorDomain, code: ASExtensionError.userInteractionRequired.rawValue))
            return
        }
        credentialProvider.identifier = credentialIdentity.serviceIdentifier
        if !environment.passcodeLock.hasPasscode, environment.settings.isRememberPGPPassphraseOn {
            credentialProvider.credentials(for: credentialIdentity, allowsUserInteraction: false)
        } else {
            extensionContext.cancelRequest(withError: NSError(domain: ASExtensionErrorDomain, code: ASExtensionError.userInteractionRequired.rawValue))
        }
    }

    override func prepareInterfaceToProvideCredential(for credentialIdentity: ASPasswordCredentialIdentity) {
        if let error = Globals.startupError {
            showStartupError(error)
            return
        }
        let provideCredentials = { [unowned self] in
            credentialProvider.credentials(for: credentialIdentity, allowsUserInteraction: true)
        }
        guard environment.passcodeLock.hasPasscode else {
            visiblePresenter.whenVisible(provideCredentials)
            return
        }
        view.isHidden = true
        passcodelock.presentPasscodeLock(self) { [unowned self] in
            view.isHidden = false
            provideCredentials()
        }
    }

    private func showStartupError(_ error: AppError) {
        let alert = UIAlertController.showErrorAlert(title: "Error".localize(), message: error.localizedDescription) { [unowned self] _ in
            extensionContext.cancelRequest(withError: NSError(domain: ASExtensionErrorDomain, code: ASExtensionError.failed.rawValue))
        }
        visiblePresenter.present(alert)
    }

    @objc
    private func cancel(_: AnyObject?) {
        extensionContext.cancelRequest(withError: NSError(domain: "PassExtension", code: 0))
    }
}

extension CredentialProviderViewController: PasswordSelectionDelegate {
    func selected(password: PasswordTableEntry) {
        credentialProvider.persistAndProvideCredentials(with: password.passwordEntity.path)
    }
}
