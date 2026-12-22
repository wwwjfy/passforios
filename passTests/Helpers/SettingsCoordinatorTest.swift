//
//  SettingsCoordinatorTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassServices
import PassStorage
import SwiftUI
import UIKit
import XCTest

@testable import Pass

@MainActor
final class SettingsCoordinatorTest: XCTestCase {
    private var environment: AppEnvironment {
        (UIApplication.shared.delegate as! AppDelegate).environment
    }

    private let storyboard = UIStoryboard(name: "Main", bundle: Bundle(for: AppDelegate.self))
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        try await super.tearDown()
    }

    func testShowsTheSettingsListAndGeneral() throws {
        let root = try XCTUnwrap(storyboard.instantiateInitialViewController())

        let coordinator = try XCTUnwrap(SettingsCoordinator(settingsTabIn: root, environment: environment))
        coordinator.start()

        let list = try XCTUnwrap(coordinator.navigationController?.viewControllers.first as? UIHostingController<SettingsView>)
        XCTAssertTrue(list.rootView.model === coordinator.settings)
        XCTAssertEqual(descendants(of: coordinator.splitViewController).compactMap { $0 as? UIHostingController<GeneralSettingsView> }.count, 1)
    }

    func testSettingsListRowsShowTheirScreens() throws {
        let coordinator = try makeCoordinator()
        let navigation = try settingsList(coordinator).rootView.navigation

        navigation.showGeneral()
        settle(coordinator)
        try assertShows(UIHostingController<GeneralSettingsView>.self, coordinator)
        navigation.showPasswordRepository()
        settle(coordinator)
        try assertShows(UIHostingController<GitRepositorySettingsView>.self, coordinator)
        navigation.importPGPKey(.armor)
        settle(coordinator)
        try assertShows(PGPKeyArmorImportTableViewController.self, coordinator)
        navigation.showAdvanced()
        settle(coordinator)
        try assertShows(UIHostingController<AdvancedSettingsView>.self, coordinator)
        navigation.showAbout()
        settle(coordinator)
        try assertShows(UIHostingController<AboutView>.self, coordinator)
    }

    func testSelectingATabLeavesTheScreenShownInPlaceOfTheList() throws {
        let coordinator = try makeCoordinator()
        let tabBarController = try XCTUnwrap(coordinator.splitViewController.tabBarController)
        try settingsList(coordinator).rootView.navigation.onAppear()
        XCTAssertTrue(tabBarController.delegate === coordinator)
        coordinator.showAdvancedSettings()
        settle(coordinator)
        let navigationController = try XCTUnwrap(coordinator.navigationController)
        waitUntil { navigationController.viewControllers.count > 1 }

        tabBarController.delegate?.tabBarController?(tabBarController, didSelect: coordinator.splitViewController)

        waitUntil { navigationController.viewControllers.count == 1 }
    }

    func testFindsNoSettingsTabElsewhere() {
        XCTAssertNil(SettingsCoordinator(settingsTabIn: UITabBarController(), environment: environment))
    }

    func testShowsTheDetailScreens() throws {
        let coordinator = try makeCoordinator()

        coordinator.showGeneralSettings()
        settle(coordinator)
        try assertShows(UIHostingController<GeneralSettingsView>.self, coordinator)
        coordinator.showGitRepositorySettings()
        settle(coordinator)
        try assertShows(UIHostingController<GitRepositorySettingsView>.self, coordinator)
        coordinator.showAdvancedSettings()
        settle(coordinator)
        try assertShows(UIHostingController<AdvancedSettingsView>.self, coordinator)
        coordinator.showAbout()
        settle(coordinator)
        try assertShows(UIHostingController<AboutView>.self, coordinator)
    }

    func testShowsThePGPKeyImportForms() throws {
        let coordinator = try makeCoordinator()

        coordinator.importPGPKey(using: .url)
        settle(coordinator)
        XCTAssertNotNil(try assertShows(PGPKeyURLImportTableViewController.self, coordinator).onSave)
        coordinator.importPGPKey(using: .armor)
        settle(coordinator)
        let armor = try assertShows(PGPKeyArmorImportTableViewController.self, coordinator)
        XCTAssertNotNil(armor.onSave)
        XCTAssertTrue(armor.coordinator === coordinator)
        coordinator.importPGPKey(using: .file)
        settle(coordinator)
        XCTAssertNotNil(try assertShows(PGPKeyFileImportTableViewController.self, coordinator).onSave)
    }

    func testSavingAnIncompletePGPKeyFormStaysOnIt() throws {
        let coordinator = try makeCoordinator()
        coordinator.importPGPKey(using: .armor)
        settle(coordinator)
        let armor = try assertShows(PGPKeyArmorImportTableViewController.self, coordinator)
        let navigationController = try XCTUnwrap(coordinator.navigationController)
        let depth = navigationController.viewControllers.count

        armor.onSave?()
        settle(coordinator)

        XCTAssertEqual(navigationController.viewControllers.count, depth)
        XCTAssertTrue(armor.presentedViewController is UIAlertController)
    }

    func testCloningReturnsToTheSettingsList() throws {
        let coordinator = try makeCoordinator()
        coordinator.showGitRepositorySettings()
        settle(coordinator)
        let gitRepository = try assertShows(UIHostingController<GitRepositorySettingsView>.self, coordinator)
        let navigationController = try XCTUnwrap(coordinator.navigationController)
        waitUntil { navigationController.viewControllers.count > 1 }

        gitRepository.rootView.model.onSave?()

        waitUntil { navigationController.viewControllers.count == 1 }
    }

    func testPushesTheSSHKeyImportFormsOntoTheGitServerForm() throws {
        let coordinator = try makeCoordinator()
        coordinator.showGitRepositorySettings()
        settle(coordinator)
        let gitRepository = try assertShows(UIHostingController<GitRepositorySettingsView>.self, coordinator)

        for (form, expected) in [
            (SettingsCoordinator.KeyImportForm.url, SSHKeyURLImportTableViewController.self as UIViewController.Type),
            (.armor, SSHKeyArmorImportTableViewController.self),
            (.file, SSHKeyFileImportTableViewController.self),
        ] {
            gitRepository.rootView.model.showSSHKeyForm?(form)
            settle(coordinator)
            let shown = try XCTUnwrap(topViewController(after: gitRepository))
            XCTAssertTrue(type(of: shown) == expected, "\(shown) is no \(expected)")
            XCTAssertNotNil((shown as? SaveReporting)?.onSave)
            XCTAssertTrue((shown as? EnvironmentReceiving)?.environment === environment)
        }
    }

    func testResettingTheStoreReturnsToTheSettingsList() throws {
        let coordinator = try makeCoordinator()
        coordinator.showAdvancedSettings()
        settle(coordinator)
        let advanced = try assertShows(UIHostingController<AdvancedSettingsView>.self, coordinator)
        let navigationController = try XCTUnwrap(coordinator.navigationController)
        waitUntil { navigationController.viewControllers.count > 1 }

        advanced.rootView.model.onStoreReset?()

        waitUntil { navigationController.viewControllers.count == 1 }
    }

    func testSavingTheGitSignatureReturnsToAdvanced() throws {
        let (name, email) = (Defaults.gitSignatureName, Defaults.gitSignatureEmail)
        defer {
            Defaults.gitSignatureName = name
            Defaults.gitSignatureEmail = email
        }
        let coordinator = try makeCoordinator()
        coordinator.showAdvancedSettings()
        settle(coordinator)
        let advanced = try assertShows(UIHostingController<AdvancedSettingsView>.self, coordinator)
        var saved = false

        coordinator.showGitSignature(from: advanced) { saved = true }
        settle(coordinator)
        let gitSignature = try XCTUnwrap(topViewController(after: advanced) as? UIHostingController<GitSignatureView>)
        gitSignature.rootView.model.name = "Alice"
        gitSignature.rootView.model.email = "alice@example.com"
        gitSignature.rootView.model.save()

        XCTAssertEqual(Defaults.gitSignatureName, "Alice")
        XCTAssertEqual(Defaults.gitSignatureEmail, "alice@example.com")
        XCTAssertTrue(saved)
        waitUntil { self.topViewController(after: advanced) == nil }
    }

    func testShowsThePagesBelowGeneralAndAbout() throws {
        let coordinator = try makeCoordinator()
        coordinator.showAbout()
        settle(coordinator)
        let about = try assertShows(UIHostingController<AboutView>.self, coordinator)

        for (page, expected) in [
            (SettingsCoordinator.Page.openSourceComponents, UIHostingController<OpenSourceComponentsView>.self as UIViewController.Type),
            (.specialThanks, UIHostingController<SpecialThanksView>.self),
            (.aboutRepository, UIHostingController<AboutRepositoryView>.self),
            (.commitLogs, UIHostingController<CommitLogsView>.self),
        ] {
            coordinator.show(page, from: about)
            settle(coordinator)
            let shown = try XCTUnwrap(topViewController(after: about))
            XCTAssertTrue(type(of: shown) == expected, "\(shown) is no \(expected)")
        }
    }

    func testScanKeyQRCodePushesTheScannerOntoTheForm() throws {
        let coordinator = try makeCoordinator()
        coordinator.importPGPKey(using: .armor)
        settle(coordinator)
        let armor = try assertShows(PGPKeyArmorImportTableViewController.self, coordinator)

        coordinator.scanKeyQRCode(for: armor)
        settle(coordinator)

        let scanner = try XCTUnwrap(topViewController(after: armor) as? QRScannerController)
        XCTAssertTrue(scanner.delegate === armor)
    }

    private func makeCoordinator() throws -> SettingsCoordinator {
        let root = try XCTUnwrap(storyboard.instantiateInitialViewController() as? UITabBarController)
        environment.inject(into: root)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = root
        window.makeKeyAndVisible()
        self.window = window
        let coordinator = try XCTUnwrap(SettingsCoordinator(settingsTabIn: root, environment: environment))
        root.selectedViewController = coordinator.splitViewController
        window.layoutIfNeeded()
        coordinator.start()
        return coordinator
    }

    /// Finds the newest screen of `type` in the Settings tab, set up with the environment.
    @discardableResult
    private func assertShows<ViewController: UIViewController>(_: ViewController.Type, _ coordinator: SettingsCoordinator) throws -> ViewController {
        let shown = try XCTUnwrap(descendants(of: coordinator.splitViewController).compactMap { $0 as? ViewController }.last)
        if let receiving = shown as? EnvironmentReceiving {
            XCTAssertTrue(receiving.environment === environment)
        }
        if let coordinated = shown as? SettingsCoordinated {
            XCTAssertTrue(coordinated.coordinator === coordinator)
        }
        return shown
    }

    private func settingsList(_ coordinator: SettingsCoordinator) throws -> UIHostingController<SettingsView> {
        try XCTUnwrap(coordinator.navigationController?.viewControllers.first as? UIHostingController<SettingsView>)
    }

    /// The screen on top of `viewController` in its navigation stack.
    private func topViewController(after viewController: UIViewController) -> UIViewController? {
        guard let stack = viewController.navigationController?.viewControllers, let index = stack.firstIndex(of: viewController) else {
            return nil
        }
        return stack.count > index + 1 ? stack.last : nil
    }

    private func descendants(of viewController: UIViewController) -> [UIViewController] {
        [viewController] + viewController.children.flatMap(descendants(of:))
    }

    /// Waits until no navigation controller of the Settings tab is in a transition; pushes during one are dropped.
    private func settle(_ coordinator: SettingsCoordinator) {
        waitUntil {
            self.descendants(of: coordinator.splitViewController)
                .compactMap { $0 as? UINavigationController }
                .allSatisfy { $0.transitionCoordinator == nil }
        }
    }

    private func waitUntil(_ condition: @escaping @MainActor () -> Bool) {
        let met = expectation(for: NSPredicate { _, _ in MainActor.assumeIsolated { condition() } }, evaluatedWith: nil)
        wait(for: [met], timeout: 5)
    }
}
