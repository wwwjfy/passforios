//
//  PasswordsCoordinatorTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassServices
import PassStorage
import UIKit
import XCTest

@testable import Pass

@MainActor
final class PasswordsCoordinatorTest: XCTestCase {
    private var environment: AppEnvironment {
        (UIApplication.shared.delegate as! AppDelegate).environment
    }

    private let storyboard = UIStoryboard(name: "Main", bundle: Bundle(for: AppDelegate.self))
    private let persistence = PersistenceController(
        storeURL: URL(fileURLWithPath: "/dev/null"),
        repositoryURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    )
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        try await super.tearDown()
    }

    func testTakesOverThePasswordListOfTheStoryboardRoot() throws {
        let root = try XCTUnwrap(storyboard.instantiateInitialViewController())

        let coordinator = try XCTUnwrap(PasswordsCoordinator(passwordsTabIn: root, environment: environment))
        coordinator.start()

        let list = try XCTUnwrap(coordinator.navigationController.viewControllers.first as? PasswordNavigationViewController)
        XCTAssertTrue(list.coordinator === coordinator)
    }

    func testFindsNoPasswordsTabElsewhere() {
        XCTAssertNil(PasswordsCoordinator(passwordsTabIn: UITabBarController(), environment: environment))
    }

    func testShowFolderPushesAListOfTheFolder() throws {
        let (coordinator, navigationController) = try makeCoordinator()
        let folder = PasswordEntity.insert(name: "email", path: "email", isDir: true, into: persistence.viewContext())

        coordinator.showFolder(folder)

        let list = try XCTUnwrap(navigationController.viewControllers.last as? PasswordNavigationViewController)
        XCTAssertEqual(navigationController.viewControllers.count, 2)
        XCTAssertTrue(list.parentPasswordEntity === folder)
        XCTAssertTrue(list.coordinator === coordinator)
        XCTAssertTrue(list.environment === environment)
    }

    func testShowPasswordPushesItsDetail() throws {
        let (coordinator, navigationController) = try makeCoordinator()
        let entity = PasswordEntity.insert(name: "github", path: "github.gpg", isDir: false, into: persistence.viewContext())

        coordinator.showPassword(entity)

        let detail = try XCTUnwrap(navigationController.viewControllers.last as? PasswordDetailTableViewController)
        XCTAssertTrue(detail.passwordEntity === entity)
        XCTAssertTrue(detail.coordinator === coordinator)
        XCTAssertTrue(detail.environment === environment)
    }

    func testAddPasswordPresentsTheFormPrefilledWithTheFolder() throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        let list = PasswordNavigationViewController()

        coordinator.addPassword(inFolder: "email", from: list)

        let editor = try XCTUnwrap(presentedRoot(of: navigationController) as? AddPasswordTableViewController)
        XCTAssertEqual(editor.defaultDirPrefix, "email/")
        XCTAssertTrue(editor.coordinator === coordinator)
        XCTAssertTrue(editor.environment === environment)
    }

    func testAddPasswordAtTheRootHasNoFolderPrefix() throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)

        coordinator.addPassword(inFolder: nil, from: PasswordNavigationViewController())

        let editor = try XCTUnwrap(presentedRoot(of: navigationController) as? AddPasswordTableViewController)
        XCTAssertEqual(editor.defaultDirPrefix, "")
    }

    func testCancellingTheAddFormDismissesIt() throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        coordinator.addPassword(inFolder: nil, from: PasswordNavigationViewController())
        let editor = try XCTUnwrap(presentedRoot(of: navigationController) as? AddPasswordTableViewController)

        editor.onFinish?(nil)

        waitUntilDismissed(navigationController)
    }

    func testSavingTheEditFormHandsThePasswordToTheDetail() throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        let detail = PasswordDetailTableViewController()
        let password = Password(name: "github", path: "github.gpg", plainText: "secret\n")

        coordinator.editPassword(password, from: detail)
        let editor = try XCTUnwrap(presentedRoot(of: navigationController) as? EditPasswordTableViewController)
        XCTAssertTrue(editor.password === password)
        XCTAssertTrue(editor.coordinator === coordinator)
        editor.onFinish?(.save(password))

        XCTAssertTrue(detail.password === password)
        waitUntilDismissed(navigationController)
    }

    func testCancellingTheEditFormLeavesTheDetailAlone() throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        let detail = PasswordDetailTableViewController()

        coordinator.editPassword(Password(name: "github", path: "github.gpg", plainText: "secret\n"), from: detail)
        let editor = try XCTUnwrap(presentedRoot(of: navigationController) as? EditPasswordTableViewController)
        editor.onFinish?(.cancel)

        XCTAssertNil(detail.password)
        waitUntilDismissed(navigationController)
    }

    func testShowRawPasswordPresentsTheText() throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        let password = Password(name: "github", path: "github.gpg", plainText: "secret\n")

        coordinator.showRawPassword(password)

        let presented = try XCTUnwrap(navigationController.presentedViewController)
        XCTAssertEqual(presented.modalTransitionStyle, .flipHorizontal)
        let raw = try XCTUnwrap((presented as? UINavigationController)?.viewControllers.first as? RawPasswordViewController)
        XCTAssertTrue(raw.password === password)
    }

    func testScanOTPQRCodePushesTheScannerOntoTheForm() throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        coordinator.addPassword(inFolder: nil, from: PasswordNavigationViewController())
        let editor = try XCTUnwrap(presentedRoot(of: navigationController) as? AddPasswordTableViewController)
        let form = try XCTUnwrap(editor.navigationController)

        coordinator.scanOTPQRCode(for: editor)

        let scanner = try XCTUnwrap(form.viewControllers.last as? QRScannerController)
        XCTAssertTrue(scanner.delegate === editor)
    }

    private func makeCoordinator(inWindow: Bool = false) throws -> (PasswordsCoordinator, UINavigationController) {
        let navigationController = UINavigationController(rootViewController: UIViewController())
        if inWindow {
            let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.rootViewController = navigationController
            window.makeKeyAndVisible()
            self.window = window
        }
        let coordinator = PasswordsCoordinator(navigationController: navigationController, environment: environment, storyboard: storyboard)
        return (coordinator, navigationController)
    }

    private func presentedRoot(of navigationController: UINavigationController) -> UIViewController? {
        (navigationController.presentedViewController as? UINavigationController)?.viewControllers.first
    }

    private func waitUntilDismissed(_ navigationController: UINavigationController) {
        let dismissed = expectation(for: NSPredicate { _, _ in navigationController.presentedViewController == nil }, evaluatedWith: nil)
        wait(for: [dismissed], timeout: 5)
    }
}
