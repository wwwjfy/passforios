//
//  PasswordsCoordinatorTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassServices
import PassStorage
import PassUI
import SwiftUI
import UIKit
import XCTest

@testable import Pass

@MainActor
final class PasswordsCoordinatorTest: XCTestCase {
    private var test: TestEnvironment!
    private var environment: AppEnvironment {
        test.environment
    }

    private let persistence = PersistenceController(
        storeURL: URL(fileURLWithPath: "/dev/null"),
        repositoryURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    )
    private var window: UIWindow?

    override func setUp() async throws {
        try await super.setUp()
        test = TestEnvironment()
        test.settings.isShowFolderOn = true
    }

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        test.removeRepository()
        test = nil
        try await super.tearDown()
    }

    func testStartShowsTheRootListInThePasswordsTab() throws {
        let root = MainTabBarController()

        let coordinator = try XCTUnwrap(PasswordsCoordinator(passwordsTabIn: root, environment: environment))
        coordinator.start()

        XCTAssertEqual(coordinator.navigationController.tabBarItem.title, "Passwords")
        let list = try XCTUnwrap(model(of: coordinator.navigationController.viewControllers.first))
        XCTAssertTrue(list.isRoot)
    }

    func testFindsNoPasswordsTabElsewhere() {
        XCTAssertNil(PasswordsCoordinator(passwordsTabIn: UITabBarController(), environment: environment))
    }

    func testShowFolderPushesAListOfTheFolder() async throws {
        let (coordinator, navigationController) = try makeCoordinator()
        let folder = try await emailFolder()

        coordinator.showFolder(folder)

        let list = try XCTUnwrap(model(of: navigationController.viewControllers.last))
        XCTAssertEqual(navigationController.viewControllers.count, 2)
        XCTAssertTrue(list.folder === folder)
        XCTAssertEqual(list.groups.flatMap(\.entries).map(\.title), ["work"])
    }

    func testListAddsInItsFolder() async throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        try await coordinator.showFolder(emailFolder())
        let list = try XCTUnwrap(model(of: navigationController.viewControllers.last))

        list.navigation.addPassword("email")

        let editor = try XCTUnwrap(editorModel(of: navigationController))
        XCTAssertEqual(editor.name, "email/")
    }

    func testListLeavingAFolderPopsToTheRoot() async throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        try await coordinator.showFolder(emailFolder())
        let list = try XCTUnwrap(model(of: navigationController.viewControllers.last))

        list.navigation.leaveFolder()

        await waitUntilRoot(navigationController)
    }

    func testChangingTheDisplaySettingsPopsToTheRoot() async throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        coordinator.start()
        try await coordinator.showFolder(emailFolder())

        NotificationCenter.default.post(name: .passwordDisplaySettingChanged, object: nil)

        await waitUntilRoot(navigationController)
    }

    func testTappingThePasswordsTabTwiceScrollsTheVisibleListToTheTop() throws {
        let root = MainTabBarController()
        let coordinator = try XCTUnwrap(PasswordsCoordinator(passwordsTabIn: root, environment: environment))
        coordinator.start()
        let list = try XCTUnwrap(model(of: coordinator.navigationController.viewControllers.first))
        list.navigation.onAppear()
        XCTAssertTrue(root.delegate === coordinator)

        coordinator.tabBarController(root, didSelect: coordinator.navigationController)
        XCTAssertEqual(list.scrollToTopRequests, 0)
        coordinator.tabBarController(root, didSelect: coordinator.navigationController)
        XCTAssertEqual(list.scrollToTopRequests, 1)
        coordinator.tabBarController(root, didSelect: coordinator.navigationController)
        XCTAssertEqual(list.scrollToTopRequests, 1)
    }

    func testShowPasswordPushesItsDetail() throws {
        let (coordinator, navigationController) = try makeCoordinator()
        let entity = PasswordEntity.insert(name: "github", path: "github.gpg", isDir: false, into: persistence.viewContext())

        coordinator.showPassword(entity)

        let detail = try XCTUnwrap(detailModel(of: navigationController.viewControllers.last))
        XCTAssertTrue(detail.entity === entity)
    }

    func testTheDetailLeavesOnlyWhenItIsOnTop() async throws {
        let (coordinator, navigationController) = try makeCoordinator()
        coordinator.showPassword(PasswordEntity.insert(name: "github", path: "github.gpg", isDir: false, into: persistence.viewContext()))
        let detail = try XCTUnwrap(detailModel(of: navigationController.viewControllers.last))
        navigationController.pushViewController(UIViewController(), animated: false)

        detail.navigation.leave()
        XCTAssertEqual(navigationController.viewControllers.count, 3)

        navigationController.popViewController(animated: false)
        detail.navigation.leave()
        await waitUntilRoot(navigationController)
    }

    func testTheDetailLeavesToTheRootFromUnderAnotherScreen() async throws {
        let (coordinator, navigationController) = try makeCoordinator()
        coordinator.showPassword(PasswordEntity.insert(name: "github", path: "github.gpg", isDir: false, into: persistence.viewContext()))
        let detail = try XCTUnwrap(detailModel(of: navigationController.viewControllers.last))
        navigationController.pushViewController(UIViewController(), animated: false)

        detail.navigation.leaveToRoot()

        await waitUntilRoot(navigationController)
    }

    func testAClosedDetailKeepsTheScreenOpenedAfterIt() async throws {
        let (coordinator, navigationController) = try makeCoordinator()
        coordinator.showPassword(PasswordEntity.insert(name: "github", path: "github.gpg", isDir: false, into: persistence.viewContext()))
        let closed = try XCTUnwrap(navigationController.viewControllers.last)
        let detail = try XCTUnwrap(detailModel(of: closed))
        navigationController.popViewController(animated: false)
        let opened = UIViewController()
        navigationController.pushViewController(opened, animated: false)

        withExtendedLifetime(closed) {
            detail.navigation.leaveToRoot()
        }

        // The stack changes only some time after a pop.
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertTrue(navigationController.topViewController === opened)
    }

    func testTheDetailOpensTheEditForm() throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        coordinator.showPassword(PasswordEntity.insert(name: "github", path: "github.gpg", isDir: false, into: persistence.viewContext()))
        let detail = try XCTUnwrap(detailModel(of: navigationController.viewControllers.last))
        let password = Password(name: "github", path: "github.gpg", plainText: "secret\n")

        detail.navigation.edit(password)
        let editor = try XCTUnwrap(editorModel(of: navigationController))
        XCTAssertTrue(editor.isEditing)
    }

    func testReturningToTheAppKeepsTheDetailOfADeletedPasswordUnderItsEditForm() async throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        coordinator.showPassword(PasswordEntity.insert(name: "github", path: "github.gpg", isDir: false, into: persistence.viewContext()))
        let detail = try XCTUnwrap(detailModel(of: navigationController.viewControllers.last))
        detail.navigation.edit(Password(name: "github", path: "github.gpg", plainText: "secret\n"))

        try await Task.sleep(for: .milliseconds(700))

        await detail.reloadAfterPossibleUpdate()

        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(navigationController.viewControllers.count, 2)
    }

    func testAddPasswordPresentsTheFormPrefilledWithTheFolder() throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        let list = UIViewController()

        coordinator.addPassword(inFolder: "email", from: list)

        let editor = try XCTUnwrap(editorModel(of: navigationController))
        XCTAssertEqual(editor.name, "email/")
        XCTAssertFalse(editor.isEditing)
    }

    func testAddPasswordAtTheRootHasNoFolderPrefix() throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)

        coordinator.addPassword(inFolder: nil, from: UIViewController())

        let editor = try XCTUnwrap(editorModel(of: navigationController))
        XCTAssertEqual(editor.name, "")
    }

    func testCancellingTheAddFormDismissesIt() throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        coordinator.addPassword(inFolder: nil, from: UIViewController())
        let editor = try XCTUnwrap(editorModel(of: navigationController))

        editor.cancel()

        waitUntilDismissed(navigationController)
    }

    func testSavingTheEditFormHandsThePasswordToTheDetail() throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        let detail = makeDetailModel()
        let password = Password(name: "github", path: "github.gpg", plainText: "secret\n")

        coordinator.editPassword(password, from: detail)
        let editor = try XCTUnwrap(editorModel(of: navigationController))
        XCTAssertEqual(editor.name, "github")
        editor.save()

        let handed = expectation(for: NSPredicate { _, _ in detail.password === password }, evaluatedWith: nil)
        wait(for: [handed], timeout: 5)
        waitUntilDismissed(navigationController)
    }

    func testCancellingTheEditFormLeavesTheDetailAlone() throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        let detail = makeDetailModel()

        coordinator.editPassword(Password(name: "github", path: "github.gpg", plainText: "secret\n"), from: detail)
        let editor = try XCTUnwrap(editorModel(of: navigationController))
        editor.cancel()

        XCTAssertNil(detail.password)
        waitUntilDismissed(navigationController)
    }

    func testSwipingTheEditFormDownCancelsIt() async throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        let detail = makeDetailModel()
        coordinator.editPassword(Password(name: "github", path: "github.gpg", plainText: "secret\n"), from: detail)
        let presentation = try XCTUnwrap(navigationController.presentedViewController?.presentationController)
        let delegate = try XCTUnwrap(presentation.delegate)
        XCTAssertNotNil(detail.editor)

        delegate.presentationControllerDidDismiss?(presentation)

        let closed = expectation(for: NSPredicate { _, _ in detail.editor == nil }, evaluatedWith: nil)
        await fulfillment(of: [closed], timeout: 5)
    }

    func testSwipingTheRawTextDownGoesBack() async throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        let detail = makeDetailModel()
        coordinator.showRawPassword(Password(name: "github", path: "github.gpg", plainText: "secret\n"), from: detail)
        let presentation = try XCTUnwrap(navigationController.presentedViewController?.presentationController)

        presentation.delegate?.presentationControllerDidDismiss?(presentation)

        let closed = expectation(for: NSPredicate { _, _ in detail.rawText == nil }, evaluatedWith: nil)
        await fulfillment(of: [closed], timeout: 5)
    }

    func testShowRawPasswordPresentsTheText() throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        let detail = makeDetailModel()
        let password = Password(name: "github", path: "github.gpg", plainText: "secret\n")

        coordinator.showRawPassword(password, from: detail)
        XCTAssertNotNil(detail.rawText)

        let presented = try XCTUnwrap(navigationController.presentedViewController as? UINavigationController)
        XCTAssertEqual(presented.modalTransitionStyle, .flipHorizontal)
        let raw = try XCTUnwrap(presented.viewControllers.first as? UIHostingController<RawPasswordView>)
        XCTAssertTrue(raw.rootView.password === password)

        raw.rootView.onBack()
        waitUntilDismissed(navigationController)
        let closed = expectation(for: NSPredicate { _, _ in detail.rawText == nil }, evaluatedWith: nil)
        wait(for: [closed], timeout: 5)
    }

    func testDeletingFromTheEditFormDeletesThroughTheDetail() async throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        let detail = makeDetailModel()
        var left = false
        detail.navigation.leave = { left = true }

        coordinator.editPassword(Password(name: "github", path: "github.gpg", plainText: "secret\n"), from: detail)
        let editor = try XCTUnwrap(editorModel(of: navigationController))
        editor.requestDeletion()
        try XCTUnwrap(editor.alert?.actions.first).perform()

        // Without a repository the deletion fails; the detail tells and leaves after the alert.
        let alerted = expectation(for: NSPredicate { _, _ in detail.alert != nil }, evaluatedWith: nil)
        await fulfillment(of: [alerted], timeout: 5)
        try XCTUnwrap(detail.alert?.actions.first).perform()
        XCTAssertTrue(left)
    }

    func testScanningAnOTPCodeAddsItToTheFormAndReturns() throws {
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        coordinator.progressPresenter = RecordingProgressPresenter()
        coordinator.addPassword(inFolder: nil, from: UIViewController())
        let form = try XCTUnwrap(presentedRoot(of: navigationController))
        let editor = try XCTUnwrap(editorModel(of: navigationController))
        editor.additions = "note: hi"

        editor.scanOTPQRCode()
        let stack = try XCTUnwrap(form.navigationController)
        let scanner = try XCTUnwrap(stack.viewControllers.last as? UIHostingController<QRScannerView>)
        XCTAssertEqual(scanner.rootView.title, "ScanOtpQrCodes".localize())
        scanner.rootView.model.detected(.code("not a token"))
        XCTAssertEqual(scanner.rootView.model.message, "InvalidTokenUrl".localize())
        scanner.rootView.model.detected(.code("otpauth://totp/test?secret=JBSWY3DPEHPK3PXP"))

        XCTAssertEqual(editor.additions, "note: hi\notpauth://totp/test?secret=JBSWY3DPEHPK3PXP")
        let returned = expectation(for: NSPredicate { _, _ in stack.topViewController === form }, evaluatedWith: nil)
        wait(for: [returned], timeout: 5)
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
        let coordinator = PasswordsCoordinator(navigationController: navigationController, environment: environment)
        return (coordinator, navigationController)
    }

    private func emailFolder() async throws -> PasswordEntity {
        let work = try await environment.passwordStore.index.insert(Password(name: "work", path: "email/work.gpg", plainText: "secret"))
        return try XCTUnwrap(work?.parent)
    }

    private func waitUntilRoot(_ navigationController: UINavigationController) async {
        let popped = expectation(for: NSPredicate { _, _ in navigationController.viewControllers.count == 1 }, evaluatedWith: nil)
        await fulfillment(of: [popped], timeout: 5)
    }

    private func model(of viewController: UIViewController?) -> PasswordListModel? {
        (viewController as? UIHostingController<PasswordListView>)?.rootView.model
    }

    private func detailModel(of viewController: UIViewController?) -> PasswordDetailModel? {
        (viewController as? UIHostingController<PasswordDetailView>)?.rootView.model
    }

    private func makeDetailModel() -> PasswordDetailModel {
        let entity = PasswordEntity.insert(name: "github", path: "github.gpg", isDir: false, into: persistence.viewContext())
        return PasswordDetailModel(
            environment: environment,
            entity: entity,
            progressPresenter: RecordingProgressPresenter(),
            makePassphraseProvider: { AlertPassphraseProvider(controller: UIViewController()) },
            supportsYubiKey: false
        )
    }

    private func editorModel(of navigationController: UINavigationController) -> PasswordEditorModel? {
        (presentedRoot(of: navigationController) as? UIHostingController<PasswordEditorView>)?.rootView.model
    }

    private func presentedRoot(of navigationController: UINavigationController) -> UIViewController? {
        (navigationController.presentedViewController as? UINavigationController)?.viewControllers.first
    }

    private func waitUntilDismissed(_ navigationController: UINavigationController) {
        let dismissed = expectation(for: NSPredicate { _, _ in navigationController.presentedViewController == nil }, evaluatedWith: nil)
        wait(for: [dismissed], timeout: 5)
    }
}
