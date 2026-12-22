//
//  SceneDelegate.swift
//  pass
//
//  Created by Tony Wang on 6/10/2026.
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassServices
import PassStorage
import PassUI
import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var passwordsCoordinator: PasswordsCoordinator?
    private var settingsCoordinator: SettingsCoordinator?

    private var environment: AppEnvironment {
        (UIApplication.shared.delegate as! AppDelegate).environment
    }

    private lazy var passcodeLockPresenter = PasscodeLockPresenter(
        mainWindow: window,
        passcodeLock: environment.passcodeLock,
        passwordStore: environment.passwordStore
    )

    func scene(_ scene: UIScene, willConnectTo _: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else {
            return
        }
        let window = UIWindow(windowScene: windowScene)
        self.window = window
        if let error = Globals.startupError {
            window.rootViewController = StartupErrorViewController(error: error)
            window.makeKeyAndVisible()
            return
        }
        let rootViewController = MainTabBarController()
        window.rootViewController = rootViewController
        window.makeKeyAndVisible()
        startCoordinators(in: rootViewController)
        presentPasscodeLock()
        if let shortcutItem = connectionOptions.shortcutItem, SearchShortcut.matches(shortcutItem) {
            SearchShortcut.postSearchNotification()
        }
    }

    func windowScene(_: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        guard Globals.startupError == nil, SearchShortcut.matches(shortcutItem) else {
            completionHandler(false)
            return
        }
        SearchShortcut.handle(in: window)
        completionHandler(true)
    }

    func sceneWillResignActive(_: UIScene) {
        window?.showPrivacyCover()
        if Globals.startupError == nil {
            environment.persistence.save()
        }
    }

    func sceneWillEnterForeground(_: UIScene) {
        guard Globals.startupError == nil else {
            return
        }
        presentPasscodeLock()
    }

    func sceneDidBecomeActive(_: UIScene) {
        window?.hidePrivacyCover()
    }

    private func startCoordinators(in rootViewController: UIViewController) {
        passwordsCoordinator = PasswordsCoordinator(passwordsTabIn: rootViewController, environment: environment)
        passwordsCoordinator?.start()
        settingsCoordinator = SettingsCoordinator(settingsTabIn: rootViewController, environment: environment)
        settingsCoordinator?.start()
    }

    private func presentPasscodeLock() {
        passcodeLockPresenter.present(windowLevel: window?.windowScene?.windows.last?.windowLevel.rawValue)
    }
}

private final class StartupErrorViewController: UIViewController {
    private let error: AppError

    init(error: AppError) {
        self.error = error
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let title = UILabel()
        title.text = "Error".localize()
        title.font = .preferredFont(forTextStyle: .title2)
        let message = UILabel()
        message.text = error.localizedDescription
        message.font = .preferredFont(forTextStyle: .body)
        message.numberOfLines = 0
        let stack = UIStackView(arrangedSubviews: [title, message])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 8
        for label in [title, message] {
            label.textAlignment = .center
            label.adjustsFontForContentSizeCategory = true
        }
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
        ])
    }
}
