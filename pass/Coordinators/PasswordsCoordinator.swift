//
//  PasswordsCoordinator.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassServices
import PassStorage
import UIKit

/// Shows the screens of the Passwords tab: folders, a password's details, the add and edit forms, the raw text and the
/// OTP QR code scanner.
@MainActor
final class PasswordsCoordinator {
    enum EditResult {
        case cancel
        case save(Password)
        case delete
    }

    let navigationController: UINavigationController
    private let environment: AppEnvironment
    private let storyboard: UIStoryboard

    init(navigationController: UINavigationController, environment: AppEnvironment, storyboard: UIStoryboard = UIStoryboard(name: "Main", bundle: nil)) {
        self.navigationController = navigationController
        self.environment = environment
        self.storyboard = storyboard
    }

    /// Finds the Passwords tab's navigation controller among the children of `rootViewController`.
    convenience init?(passwordsTabIn rootViewController: UIViewController, environment: AppEnvironment) {
        let navigationController = rootViewController.children
            .compactMap { $0 as? UINavigationController }
            .first { $0.viewControllers.first is PasswordNavigationViewController }
        guard let navigationController else {
            return nil
        }
        self.init(navigationController: navigationController, environment: environment)
    }

    /// Takes over the password list already at the root of the navigation controller.
    func start() {
        navigationController.viewControllers
            .compactMap { $0 as? PasswordNavigationViewController }
            .forEach { $0.coordinator = self }
    }

    func showFolder(_ folder: PasswordEntity) {
        let list: PasswordNavigationViewController = instantiate("passwordNavigation")
        list.coordinator = self
        list.parentPasswordEntity = folder
        navigationController.pushViewController(list, animated: true)
    }

    func showPassword(_ passwordEntity: PasswordEntity) {
        let detail: PasswordDetailTableViewController = instantiate("passwordDetail")
        detail.coordinator = self
        detail.passwordEntity = passwordEntity
        navigationController.pushViewController(detail, animated: true)
    }

    /// Presents the add form; a saved password is added from `list`, which shows the progress and any error.
    func addPassword(inFolder folderPath: String?, from list: PasswordNavigationViewController) {
        let editor: AddPasswordTableViewController = instantiate("addPassword")
        editor.coordinator = self
        if let folderPath {
            editor.defaultDirPrefix = "\(folderPath)/"
        }
        editor.onFinish = { [weak self, weak list] password in
            self?.navigationController.dismiss(animated: true)
            if let password {
                list?.passwordManager.addPassword(with: password)
            }
        }
        present(editor)
    }

    /// Presents the edit form for the password `detail` shows; `detail` saves or deletes it.
    func editPassword(_ password: Password, from detail: PasswordDetailTableViewController) {
        let editor: EditPasswordTableViewController = instantiate("editPassword")
        editor.coordinator = self
        editor.password = password
        editor.onFinish = { [weak self, weak detail] result in
            self?.navigationController.dismiss(animated: true)
            switch result {
            case .cancel:
                break
            case let .save(password):
                detail?.saveEditedPassword(password)
            case .delete:
                detail?.deletePassword()
            }
        }
        present(editor)
    }

    func showRawPassword(_ password: Password) {
        let raw: RawPasswordViewController = instantiate("rawPassword")
        raw.password = password
        let container = UINavigationController(rootViewController: raw)
        container.modalTransitionStyle = .flipHorizontal
        navigationController.present(container, animated: true)
    }

    /// Pushes the OTP QR code scanner onto the editor's form; scanned codes go to `editor`.
    func scanOTPQRCode(for editor: PasswordEditorTableViewController) {
        let scanner: QRScannerController = instantiate("otpQRScanner")
        scanner.delegate = editor
        editor.navigationController?.pushViewController(scanner, animated: true)
    }

    private func present(_ editor: UIViewController) {
        navigationController.present(UINavigationController(rootViewController: editor), animated: true)
    }

    private func instantiate<ViewController: UIViewController>(_ identifier: String) -> ViewController {
        let viewController = storyboard.instantiateViewController(withIdentifier: identifier) as! ViewController
        environment.inject(into: viewController)
        return viewController
    }
}
