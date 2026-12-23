//
//  PasswordsCoordinator.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Combine
import PassCore
import PassServices
import PassStorage
import PassUI
import SwiftUI
import UIKit
import UserNotifications

/// Shows the screens of the Passwords tab: folders, a password's details, the add and edit forms, the raw text and the
/// OTP QR code scanner.
@MainActor
final class PasswordsCoordinator: NSObject {
    /// Two taps on the Passwords tab within this time scroll the list to the top.
    static let doubleTapInterval: TimeInterval = 0.35

    let navigationController: UINavigationController
    private let environment: AppEnvironment
    var progressPresenter: ProgressPresenting = ProgressHUD.shared
    private var observations: [AnyCancellable] = []
    private weak var visibleList: PasswordListModel?
    private var tabTapTime: TimeInterval = 0

    init(navigationController: UINavigationController, environment: AppEnvironment) {
        self.navigationController = navigationController
        self.environment = environment
        super.init()
    }

    /// Finds the Passwords tab's navigation controller among the children of `rootViewController`.
    convenience init?(passwordsTabIn rootViewController: UIViewController, environment: AppEnvironment) {
        let navigationController = rootViewController.children
            .compactMap { $0 as? UINavigationController }
            .first
        guard let navigationController else {
            return nil
        }
        self.init(navigationController: navigationController, environment: environment)
    }

    /// Shows the password list at the root of the navigation controller.
    func start() {
        navigationController.setViewControllers([makeList(of: nil)], animated: false)
        let tabBarItem = navigationController.tabBarItem
        tabBarItem?.scrollEdgeAppearance = tabBarItem?.standardAppearance
        observeChanges()
        refreshBadge()
        registerNotifications()
    }

    func showFolder(_ folder: PasswordEntity) {
        navigationController.pushViewController(makeList(of: folder), animated: true)
    }

    func showPassword(_ passwordEntity: PasswordEntity) {
        weak var hostingController: UIViewController?
        let model = PasswordDetailModel(
            environment: environment,
            entity: passwordEntity,
            progressPresenter: progressPresenter,
            makePassphraseProvider: { AlertPassphraseProvider(controller: hostingController) }
        )
        var navigation = PasswordDetailModel.Navigation()
        navigation.edit = { [weak self, weak model] password in
            model.map { self?.editPassword(password, from: $0) }
        }
        navigation.showRaw = { [weak self, weak model] password in
            model.map { self?.showRawPassword(password, from: $0) }
        }
        navigation.open = { UIApplication.shared.open($0) }
        navigation.leave = { [weak self] in
            guard let self, let hostingController, navigationController.topViewController === hostingController else {
                return
            }
            navigationController.popViewController(animated: true)
        }
        navigation.leaveToRoot = { [weak self] in
            guard let self, let hostingController, navigationController.viewControllers.contains(hostingController) else {
                return
            }
            navigationController.popToRootViewController(animated: true)
        }
        model.navigation = navigation
        let detail = UIHostingController(rootView: PasswordDetailView(model: model))
        detail.navigationItem.largeTitleDisplayMode = .never
        hostingController = detail
        navigationController.pushViewController(detail, animated: true)
    }

    /// Presents the add form; a saved password is added from `list`, which shows the progress and any error.
    func addPassword(inFolder folderPath: String?, from list: UIViewController) {
        let editor = PasswordEditorModel(environment: environment, namePrefix: folderPath.map { "\($0)/" } ?? "")
        editor.onFinish = { [weak self, weak list] result in
            guard let self else {
                return
            }
            // The list of a deleted folder stays under the form. It reloads once the form is gone and the add has ended,
            // since a saved password may bring the folder back.
            var isFormClosed = false
            var isAdding = false
            let catchUp = { [weak list] in
                if isFormClosed, !isAdding {
                    (list as? UIHostingController<PasswordListView>)?.rootView.model.reload()
                }
            }
            if case let .save(password) = result, let list {
                isAdding = true
                passwordManager(in: list).addPassword(with: password) {
                    isAdding = false
                    catchUp()
                }
            }
            dismissPresented {
                isFormClosed = true
                catchUp()
            }
        }
        present(editor)
    }

    /// Presents the edit form for the password `detail` shows; `detail` saves or deletes it.
    func editPassword(_ password: Password, from detail: PasswordDetailModel) {
        let editor = PasswordEditorModel(environment: environment, editing: password)
        detail.editor = editor
        editor.onFinish = { [weak self, weak detail] result in
            // The detail may show an alert, which needs the form to be gone.
            self?.dismissPresented {
                Task {
                    switch result {
                    case .cancel:
                        await detail?.editorCancelled()
                    case let .save(password):
                        await detail?.saveEdited(password)
                    case .delete:
                        await detail?.delete()
                    }
                }
            }
        }
        present(editor)
    }

    /// Presents the raw text of the password `detail` shows.
    func showRawPassword(_ password: Password, from detail: PasswordDetailModel) {
        let raw = UIHostingController(rootView: RawPasswordView(password: password) { [weak self, weak detail] in
            self?.dismissPresented {
                Task { await detail?.rawTextClosed() }
            }
        })
        let container = UINavigationController(rootViewController: raw)
        container.modalTransitionStyle = .flipHorizontal
        container.presentationController?.delegate = self
        detail.rawText = container
        navigationController.present(container, animated: true)
    }

    /// Pushes the OTP QR code scanner onto the editor's `form`; returns to it with the scanned code added to `editor`.
    func scanOTPQRCode(for editor: PasswordEditorModel, from form: UIViewController) {
        let scanner = QRScannerModel(check: PasswordEditorModel.checkScannedOTP)
        scanner.onAccept = { [weak editor, weak form, progressPresenter] code in
            editor?.insertScannedOTP(code)
            progressPresenter.flashSuccess("Done".localize())
            if let form {
                form.navigationController?.popToViewController(form, animated: true)
            }
        }
        form.show(UIHostingController(rootView: QRScannerView(model: scanner, title: "ScanOtpQrCodes".localize())), sender: form)
    }

    private func makeList(of folder: PasswordEntity?) -> UIViewController {
        weak var hostingController: UIViewController?
        let model = PasswordListModel(environment: environment, folder: folder, progressPresenter: progressPresenter) { willPresent in
            AlertPassphraseProvider(controller: hostingController, willPresent: willPresent)
        }
        var navigation = PasswordListModel.Navigation()
        navigation.showFolder = { [weak self] in self?.showFolder($0) }
        navigation.showPassword = { [weak self] in self?.showPassword($0) }
        navigation.addPassword = { [weak self] folderPath in
            hostingController.map { self?.addPassword(inFolder: folderPath, from: $0) }
        }
        navigation.copyPassword = { [weak self] path in
            guard let self, let hostingController else {
                return
            }
            passwordManager(in: hostingController).providePasswordPasteboard(with: path)
        }
        // A list under another screen reloads when it appears again; until then that screen may hold unsaved text.
        navigation.leaveFolder = { [weak self] in
            guard let self, !isFormPresented, let hostingController, navigationController.topViewController === hostingController else {
                return
            }
            navigationController.popToRootViewController(animated: true)
        }
        navigation.onAppear = { [weak self, weak model] in
            self?.listDidAppear(model)
        }
        model.navigation = navigation
        let list = UIHostingController(rootView: PasswordListView(model: model))
        hostingController = list
        return list
    }

    private func listDidAppear(_ list: PasswordListModel?) {
        navigationController.tabBarController?.delegate = self
        visibleList = list
        refreshBadge()
    }

    private func passwordManager(in viewController: UIViewController) -> PasswordManager {
        let passwordManager = PasswordManager(viewController: viewController, environment: environment)
        passwordManager.progressPresenter = progressPresenter
        return passwordManager
    }

    private func observeChanges() {
        observations.append(environment.passwordStore.observeEvents { [weak self] event in
            if event == .updated || event == .pushed {
                self?.refreshBadge()
            }
        })
        let center = NotificationCenter.default
        observations.append(center.publisher(for: UIApplication.willEnterForegroundNotification).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshBadge() }
        })
        observations.append(center.publisher(for: .passwordDisplaySettingChanged).sink { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.navigationController.popToRootViewController(animated: true) }
        })
    }

    /// The tab shows the number of local commits not pushed yet.
    private func refreshBadge() {
        let passwordStore = environment.passwordStore
        Task {
            let numberOfLocalCommits = await passwordStore.numberOfLocalCommits
            navigationController.tabBarItem.badgeValue = numberOfLocalCommits != 0 ? "\(numberOfLocalCommits)" : nil
        }
    }

    /// Asks to show notifications and registers the OTP notification's copy action.
    private func registerNotifications() {
        let notificationCenter = UNUserNotificationCenter.current()
        notificationCenter.requestAuthorization(options: [.alert]) { _, _ in }
        let copyAction = UNNotificationAction(
            identifier: Globals.otpNotificationCopyAction,
            title: "CopyToPasteboard".localize(),
            options: []
        )
        let otpCategory = UNNotificationCategory(
            identifier: Globals.otpNotificationCategory,
            actions: [copyAction],
            intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: "",
            options: []
        )
        notificationCenter.setNotificationCategories([otpCategory])
    }

    private func present(_ editor: PasswordEditorModel) {
        weak var hostingController: UIViewController?
        editor.scanOTPQRCode = { [weak self, weak editor] in
            guard let self, let editor, let hostingController else {
                return
            }
            scanOTPQRCode(for: editor, from: hostingController)
        }
        let form = UIHostingController(rootView: PasswordEditorView(model: editor))
        hostingController = form
        let container = UINavigationController(rootViewController: form)
        container.presentationController?.delegate = self
        navigationController.present(container, animated: true)
    }

    /// The add or edit form or the raw text is open; closing it catches up with a folder deleted meanwhile.
    private var isFormPresented: Bool {
        navigationController.presentedViewController is UINavigationController
    }

    /// Runs `completion` once nothing is presented any more, also if the user already swiped the sheet away.
    private func dismissPresented(completion: @escaping @MainActor () -> Void) {
        if navigationController.presentedViewController == nil {
            completion()
        } else {
            navigationController.dismiss(animated: true, completion: completion)
        }
    }
}

extension PasswordsCoordinator: UIAdaptivePresentationControllerDelegate {
    /// Swiping a form down cancels it, swiping the raw text down goes back; UIKit doesn't call this when the app dismisses
    /// them.
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        let root = (presentationController.presentedViewController as? UINavigationController)?.viewControllers.first
        (root as? UIHostingController<PasswordEditorView>)?.rootView.model.cancel()
        (root as? UIHostingController<RawPasswordView>)?.rootView.onBack()
    }
}

extension PasswordsCoordinator: @MainActor UITabBarControllerDelegate {
    /// Tapping the Passwords tab twice quickly scrolls the visible list to the top.
    func tabBarController(_: UITabBarController, didSelect viewController: UIViewController) {
        guard viewController === navigationController else {
            return
        }
        let now = Date().timeIntervalSince1970
        if now - tabTapTime < Self.doubleTapInterval {
            visibleList?.scrollToTop()
            tabTapTime = 0
        } else {
            tabTapTime = now
        }
    }
}
