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
@testable import PassUI

@MainActor
final class SettingsCoordinatorTest: XCTestCase {
    private var environment: AppEnvironment {
        (UIApplication.shared.delegate as! AppDelegate).environment
    }

    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        try await super.tearDown()
    }

    func testShowsTheSettingsListAndGeneral() throws {
        let root = MainTabBarController()

        let coordinator = try XCTUnwrap(SettingsCoordinator(settingsTabIn: root, environment: environment))
        coordinator.start()

        let list = try XCTUnwrap(coordinator.navigationController?.viewControllers.first as? UIHostingController<SettingsView>)
        XCTAssertTrue(list.rootView.model === coordinator.settings)
        let detail = try XCTUnwrap(coordinator.splitViewController.viewControllers.last as? UINavigationController)
        XCTAssertEqual(detail.viewControllers.count, 1)
        XCTAssertTrue(detail.viewControllers.first is UIHostingController<GeneralSettingsView>)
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
        try assertShows(UIHostingController<PGPKeyArmorImportView>.self, coordinator)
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
        XCTAssertNotNil(try assertShows(UIHostingController<PGPKeyURLImportView>.self, coordinator).rootView.model.onSave)
        coordinator.importPGPKey(using: .armor)
        settle(coordinator)
        let armor = try assertShows(UIHostingController<PGPKeyArmorImportView>.self, coordinator).rootView.model
        XCTAssertNotNil(armor.onSave)
        XCTAssertNotNil(armor.scanQRCode)
        coordinator.importPGPKey(using: .file)
        settle(coordinator)
        XCTAssertNotNil(try assertShows(UIHostingController<PGPKeyFileImportView>.self, coordinator).rootView.model.onSave)
    }

    func testSavingAnIncompletePGPKeyFormStaysOnIt() throws {
        let coordinator = try makeCoordinator()
        coordinator.importPGPKey(using: .armor)
        settle(coordinator)
        let armor = try assertShows(UIHostingController<PGPKeyArmorImportView>.self, coordinator).rootView.model
        let navigationController = try XCTUnwrap(coordinator.navigationController)
        let depth = navigationController.viewControllers.count

        armor.save()
        settle(coordinator)

        XCTAssertEqual(navigationController.viewControllers.count, depth)
        XCTAssertEqual(armor.alert?.title, "CannotSave".localize())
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

        let forms: [(SettingsCoordinator.KeyImportForm, (UIViewController) -> SaveReporting?)] = [
            (.url, { ($0 as? UIHostingController<SSHKeyURLImportView>)?.rootView.model }),
            (.armor, { ($0 as? UIHostingController<SSHKeyArmorImportView>)?.rootView.model }),
            (.file, { ($0 as? UIHostingController<SSHKeyFileImportView>)?.rootView.model }),
        ]
        for (form, model) in forms {
            gitRepository.rootView.model.showSSHKeyForm?(form)
            settle(coordinator)
            let shown = try XCTUnwrap(topViewController(after: gitRepository))
            let saveReporting = try XCTUnwrap(model(shown), "\(shown) is no \(form) form")
            XCTAssertNotNil(saveReporting.onSave)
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

    func testFinishingADetailNextToTheListShowsGeneralInItsPlace() throws {
        let coordinator = try makeCoordinator(regularWidth: true)
        XCTAssertFalse(coordinator.splitViewController.isCollapsed)
        coordinator.showAdvancedSettings()
        settle(coordinator)
        let advanced = try assertShows(UIHostingController<AdvancedSettingsView>.self, coordinator)
        XCTAssertEqual(coordinator.navigationController?.viewControllers.count, 1)

        advanced.rootView.model.onStoreReset?()

        waitUntil {
            let detail = coordinator.splitViewController.viewControllers.last as? UINavigationController
            return detail?.viewControllers.first is UIHostingController<GeneralSettingsView>
        }
        XCTAssertEqual(coordinator.navigationController?.viewControllers.count, 1)
        XCTAssertTrue(descendants(of: coordinator.splitViewController).allSatisfy { !($0 is UIHostingController<AdvancedSettingsView>) })
    }

    func testTheOpenedDetailStaysWhenTheWidthBecomesCompactAndRegularAgain() throws {
        let coordinator = try makeCoordinator(regularWidth: true)
        coordinator.showAdvancedSettings()
        settle(coordinator)
        let advanced = try assertShows(UIHostingController<AdvancedSettingsView>.self, coordinator)

        resize(coordinator, to: .compact)
        XCTAssertTrue(coordinator.splitViewController.isCollapsed)
        XCTAssertTrue(advanced.viewIfLoaded?.window != nil)

        resize(coordinator, to: .regular)
        XCTAssertFalse(coordinator.splitViewController.isCollapsed)
        XCTAssertTrue(advanced.viewIfLoaded?.window != nil)
        XCTAssertEqual(coordinator.navigationController?.viewControllers.count, 1)
    }

    func testAScreenOpenedFromTheDefaultDetailStaysInCompactWidth() throws {
        let coordinator = try makeCoordinator(regularWidth: true)
        let general = try assertShows(UIHostingController<GeneralSettingsView>.self, coordinator)
        coordinator.show(.aboutRepository, from: general)
        settle(coordinator)

        resize(coordinator, to: .compact)

        let aboutRepository = try assertShows(UIHostingController<AboutRepositoryView>.self, coordinator)
        XCTAssertTrue(aboutRepository.viewIfLoaded?.window != nil)
    }

    func testTheDefaultDetailGivesWayToTheListInCompactWidth() throws {
        let coordinator = try makeCoordinator(regularWidth: true)
        resize(coordinator, to: .compact)
        XCTAssertEqual(coordinator.navigationController?.viewControllers.count, 1)

        resize(coordinator, to: .regular)
        coordinator.showAdvancedSettings()
        settle(coordinator)
        let advanced = try assertShows(UIHostingController<AdvancedSettingsView>.self, coordinator)
        advanced.rootView.model.onStoreReset?()
        settle(coordinator)
        resize(coordinator, to: .compact)
        XCTAssertEqual(coordinator.navigationController?.viewControllers.count, 1)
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

    func testScanningAKeyQRCodeFillsTheFormAndReturnsToIt() throws {
        let coordinator = try makeCoordinator()
        let progressPresenter = RecordingProgressPresenter()
        coordinator.progressPresenter = progressPresenter
        coordinator.importPGPKey(using: .armor)
        settle(coordinator)
        let armor = try assertShows(UIHostingController<PGPKeyArmorImportView>.self, coordinator)

        armor.rootView.model.scanQRCode?(.pgpPublic)
        settle(coordinator)
        let scanner = try XCTUnwrap(topViewController(after: armor) as? UIHostingController<QRScannerView>)
        let key = "-----BEGIN PGP PUBLIC KEY BLOCK-----\nkey\n-----END PGP PUBLIC KEY BLOCK-----"
        scanner.rootView.model.detected(.code(key))

        XCTAssertEqual(armor.rootView.model.publicKey, key)
        XCTAssertEqual(progressPresenter.calls.first, .success("Done".localize()))
        waitUntil { self.topViewController(after: armor) == nil }
    }

    func testScanningAnSSHKeyQRCodeReplacesTheKey() throws {
        let coordinator = try makeCoordinator()
        coordinator.progressPresenter = RecordingProgressPresenter()
        coordinator.showGitRepositorySettings()
        settle(coordinator)
        let gitRepository = try assertShows(UIHostingController<GitRepositorySettingsView>.self, coordinator)
        gitRepository.rootView.model.showSSHKeyForm?(.armor)
        settle(coordinator)
        let armor = try XCTUnwrap(topViewController(after: gitRepository) as? UIHostingController<SSHKeyArmorImportView>)
        armor.rootView.model.privateKey = "old"

        armor.rootView.model.scanQRCode?()
        settle(coordinator)
        let scanner = try XCTUnwrap(topViewController(after: armor) as? UIHostingController<QRScannerView>)
        scanner.rootView.model.detected(.code("-----BEGIN OPENSSH PRIVATE KEY-----\nkey\n-----END OPENSSH PRIVATE KEY-----"))

        XCTAssertEqual(armor.rootView.model.privateKey, "-----BEGIN OPENSSH PRIVATE KEY-----\nkey\n-----END OPENSSH PRIVATE KEY-----")
    }

    func testChangingThePasscodeShowsTheLockThenAsksForTheNewOne() throws {
        let test = TestEnvironment()
        test.environment.passcodeLock.save(passcode: "1234")
        let coordinator = try makeCoordinator(environment: test.environment)
        let settings = try XCTUnwrap(coordinator.settings)

        settings.changePasscode()
        let lock = try presentedLock(coordinator)
        enter("wrong", in: lock)
        XCTAssertFalse(lock.isBeingDismissed)
        enter("1234", in: lock)
        XCTAssertFalse(settings.setsPasscode)

        waitUntil { settings.setsPasscode && coordinator.splitViewController.presentedViewController is UIAlertController }
    }

    func testClosingTheLockKeepsThePasscode() throws {
        let test = TestEnvironment()
        test.environment.passcodeLock.save(passcode: "1234")
        let coordinator = try makeCoordinator(environment: test.environment)
        let settings = try XCTUnwrap(coordinator.settings)

        for action in [settings.changePasscode, settings.removePasscode] {
            action()
            let lock = try presentedLock(coordinator)
            lock.passcodeLockDidCancel()
            waitUntil { coordinator.splitViewController.presentedViewController == nil }

            XCTAssertFalse(settings.setsPasscode)
            XCTAssertTrue(test.environment.passcodeLock.check(passcode: "1234"))
        }
    }

    private func makeCoordinator(regularWidth: Bool = false, environment: AppEnvironment? = nil) throws -> SettingsCoordinator {
        let root = MainTabBarController()
        if regularWidth {
            root.traitOverrides.horizontalSizeClass = .regular
        }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = root
        window.makeKeyAndVisible()
        self.window = window
        let coordinator = try XCTUnwrap(SettingsCoordinator(settingsTabIn: root, environment: environment ?? self.environment))
        root.selectedViewController = coordinator.splitViewController
        window.layoutIfNeeded()
        coordinator.start()
        return coordinator
    }

    private func resize(_ coordinator: SettingsCoordinator, to sizeClass: UIUserInterfaceSizeClass) {
        window?.rootViewController?.traitOverrides.horizontalSizeClass = sizeClass
        window?.layoutIfNeeded()
        waitUntil { coordinator.splitViewController.isCollapsed == (sizeClass == .compact) }
        settle(coordinator)
    }

    private func presentedLock(_ coordinator: SettingsCoordinator) throws -> PasscodeLockViewController {
        waitUntil {
            let lock = coordinator.splitViewController.presentedViewController
            return lock?.viewIfLoaded?.window != nil && lock?.transitionCoordinator == nil
        }
        return try XCTUnwrap(coordinator.splitViewController.presentedViewController as? PasscodeLockViewController)
    }

    private func enter(_ passcode: String, in lock: PasscodeLockViewController) {
        lock.passcodeTextField?.text = passcode
        lock.passcodeTextField?.sendActions(for: .editingChanged)
    }

    /// Finds the newest screen of `type` in the Settings tab.
    @discardableResult
    private func assertShows<ViewController: UIViewController>(_: ViewController.Type, _ coordinator: SettingsCoordinator) throws -> ViewController {
        try XCTUnwrap(descendants(of: coordinator.splitViewController).compactMap { $0 as? ViewController }.last)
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
