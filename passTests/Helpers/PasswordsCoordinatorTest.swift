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
    private var remote: TestEnvironment?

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
        remote?.removeRepository()
        remote = nil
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

    func testAClosedFolderListKeepsTheScreenOpenedAfterIt() async throws {
        let (coordinator, navigationController) = try makeCoordinator()
        try await coordinator.showFolder(emailFolder())
        let closed = try XCTUnwrap(navigationController.viewControllers.last)
        let list = try XCTUnwrap(model(of: closed))
        navigationController.popViewController(animated: false)
        let opened = UIViewController()
        navigationController.pushViewController(opened, animated: false)

        withExtendedLifetime(closed) {
            list.navigation.leaveFolder()
        }

        // The stack changes only some time after a pop.
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertTrue(navigationController.topViewController === opened)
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

    func testSavingAPasswordWhoseFolderWasDeletedTellsThatItCannotBeSaved() async throws {
        let (coordinator, navigationController) = try await makeCoordinatorShowingTheOnlyPasswordOfAFolder()
        weak let detail = detailModel(of: navigationController.topViewController)
        await waitUntil { detail?.password != nil }
        detail?.edit()
        await waitUntil { self.editorModel(of: navigationController) != nil }
        let editor = try XCTUnwrap(editorModel(of: navigationController))
        editor.password = "typed"

        try await deleteTheOnlyPassword()
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(navigationController.viewControllers.count, 3)
        editor.save()

        await waitUntil { detail?.alert != nil }
        XCTAssertEqual(detail?.alert?.title, "CannotSave".localize())
        XCTAssertEqual(detail?.password?.password, "typed")
        detail?.alert?.actions.first?.perform()
        await waitUntilRoot(navigationController)
        withExtendedLifetime(coordinator) {}
    }

    func testAFolderDeletedWhileTheSaveWaitsForThePullKeepsTheTypedText() async throws {
        let (coordinator, navigationController) = try await makeCoordinatorShowingTheOnlyPasswordOfAFolder(ofAClone: true)
        weak let detail = detailModel(of: navigationController.topViewController)
        let editor = try await editTheShownPassword(in: navigationController)
        let store = try XCTUnwrap(remote).environment.passwordStore
        try await store.delete(passwordEntity: XCTUnwrap(store.fetchPasswordEntity(with: "email/work.gpg")))
        let pull = HeldPull(into: environment.passwordStore)
        await pull.waitUntilStarted()

        editor.save()
        await waitUntil { navigationController.presentedViewController == nil }
        // Long enough for the save to encrypt and to queue behind the pull.
        try await Task.sleep(for: .milliseconds(500))
        try await pull.finish()

        await waitUntil { detail?.alert != nil }
        XCTAssertNil(environment.passwordStore.fetchPasswordEntity(with: "email"))
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(navigationController.viewControllers.count, 3)
        XCTAssertEqual(detail?.alert?.title, "CannotSave".localize())
        XCTAssertEqual(detail?.password?.password, "typed")
        detail?.alert?.actions.first?.perform()
        await waitUntilRoot(navigationController)
        withExtendedLifetime(coordinator) {}
    }

    func testAFolderDeletedWhileAskingToOverwriteKeepsTheTypedText() async throws {
        let (coordinator, navigationController) = try await makeCoordinatorShowingTheOnlyPasswordOfAFolder()
        weak let detail = detailModel(of: navigationController.topViewController)
        try await saveAnEditOfAPasswordChangedMeanwhile(in: navigationController)
        await waitUntil { detail?.alert?.title == "Overwrite?".localize() }

        try await deleteTheOnlyPassword()
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(navigationController.viewControllers.count, 3)
        let overwrite = detail?.alert?.actions.last
        detail?.alert = nil
        // A tapped button runs its action once the alert is gone.
        await waitUntil { navigationController.presentedViewController == nil }
        overwrite?.perform()

        await waitUntil { detail?.alert?.title == "CannotSave".localize() }
        XCTAssertEqual(detail?.password?.password, "typed")
        detail?.alert?.actions.first?.perform()
        await waitUntilRoot(navigationController)
        withExtendedLifetime(coordinator) {}
    }

    func testCancellingTheOverwriteAfterTheFolderWasDeletedReturnsToTheRoot() async throws {
        let (coordinator, navigationController) = try await makeCoordinatorShowingTheOnlyPasswordOfAFolder()
        weak let detail = detailModel(of: navigationController.topViewController)
        try await saveAnEditOfAPasswordChangedMeanwhile(in: navigationController)
        await waitUntil { detail?.alert?.title == "Overwrite?".localize() }

        try await deleteTheOnlyPassword()
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(navigationController.viewControllers.count, 3)
        detail?.alert?.actions.first?.perform()

        await waitUntilRoot(navigationController)
        withExtendedLifetime(coordinator) {}
    }

    func testDeletingTheOnlyPasswordOfAFolderReturnsToTheRoot() async throws {
        let (coordinator, navigationController) = try await makeCoordinatorShowingTheOnlyPasswordOfAFolder()
        weak let detail = detailModel(of: navigationController.topViewController)
        await waitUntil { detail?.password != nil && navigationController.transitionCoordinator == nil }

        await detail?.delete()

        await waitUntilRoot(navigationController)
        withExtendedLifetime(coordinator) {}
    }

    func testCancellingTheEditFormOfAPasswordWhoseFolderWasDeletedReturnsToTheRoot() async throws {
        let (coordinator, navigationController) = try await makeCoordinatorShowingTheOnlyPasswordOfAFolder()
        weak let detail = detailModel(of: navigationController.topViewController)
        await waitUntil { detail?.password != nil }
        detail?.edit()
        await waitUntil { self.editorModel(of: navigationController) != nil }

        try await deleteTheOnlyPassword()
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(navigationController.viewControllers.count, 3)
        editorModel(of: navigationController)?.cancel()

        await waitUntilRoot(navigationController)
        withExtendedLifetime(coordinator) {}
    }

    func testClosingTheRawTextOfAPasswordWhoseFolderWasDeletedReturnsToTheRoot() async throws {
        let (coordinator, navigationController) = try await makeCoordinatorShowingTheOnlyPasswordOfAFolder()
        weak let detail = detailModel(of: navigationController.topViewController)
        await waitUntil { detail?.password != nil }
        detail?.showRaw()
        await waitUntil { navigationController.presentedViewController != nil }

        try await deleteTheOnlyPassword()
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(navigationController.viewControllers.count, 3)
        (presentedRoot(of: navigationController) as? UIHostingController<RawPasswordView>)?.rootView.onBack()

        await waitUntilRoot(navigationController)
        withExtendedLifetime(coordinator) {}
    }

    func testAddingAPasswordInAFolderThatWasDeletedSavesIt() async throws {
        let (coordinator, navigationController) = try await makeCoordinatorShowingAFolderWithOnePassword()
        weak let list = navigationController.topViewController
        model(of: list)?.navigation.addPassword("email")
        let editor = try XCTUnwrap(editorModel(of: navigationController))
        editor.name = "email/new"
        editor.password = "typed"

        try await deleteTheOnlyPassword()
        try await Task.sleep(for: .milliseconds(700))
        editor.save()

        await waitUntil { self.environment.passwordStore.fetchPasswordEntity(with: "email/new.gpg") != nil }
        waitUntilDismissed(navigationController)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(navigationController.viewControllers.count, 2)
        XCTAssertEqual(model(of: list)?.groups.flatMap(\.entries).map(\.title), ["new"])
        withExtendedLifetime(coordinator) {}
    }

    func testAddingToAnotherFolderAfterTheFolderWasDeletedReturnsToTheRoot() async throws {
        let (coordinator, navigationController) = try await makeCoordinatorShowingAFolderWithOnePassword()
        model(of: navigationController.topViewController)?.navigation.addPassword("email")
        let editor = try XCTUnwrap(editorModel(of: navigationController))
        editor.name = "other/new"
        editor.password = "typed"

        try await deleteTheOnlyPassword()
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(navigationController.viewControllers.count, 2)
        editor.save()

        await waitUntilRoot(navigationController)
        XCTAssertNotNil(environment.passwordStore.fetchPasswordEntity(with: "other/new.gpg"))
        withExtendedLifetime(coordinator) {}
    }

    func testAFailedAddAfterTheFolderWasDeletedShowsTheErrorOnTheRoot() async throws {
        let (coordinator, navigationController) = try await makeCoordinatorShowingAFolderWithOnePassword()
        _ = try await environment.passwordStore.add(password: Password(name: "github", path: "github.gpg", plainText: "secret\n"))
        model(of: navigationController.topViewController)?.navigation.addPassword("email")
        let editor = try XCTUnwrap(editorModel(of: navigationController))
        editor.name = "github"
        editor.password = "typed"

        try await deleteTheOnlyPassword()
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(navigationController.viewControllers.count, 2)
        editor.save()

        await waitUntilRoot(navigationController)
        try await Task.sleep(for: .milliseconds(700))
        let alert = try XCTUnwrap(navigationController.presentedViewController as? UIAlertController)
        XCTAssertEqual(alert.message, AppError.passwordDuplicated.localizedDescription)
        withExtendedLifetime(coordinator) {}
    }

    func testCancellingTheAddFormOfAFolderThatWasDeletedReturnsToTheRoot() async throws {
        let (coordinator, navigationController) = try await makeCoordinatorShowingAFolderWithOnePassword()
        model(of: navigationController.topViewController)?.navigation.addPassword("email")
        let editor = try XCTUnwrap(editorModel(of: navigationController))

        try await deleteTheOnlyPassword()
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(navigationController.viewControllers.count, 2)
        editor.cancel()

        await waitUntilRoot(navigationController)
        withExtendedLifetime(coordinator) {}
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

    /// Shows `email`, whose only password `work` is in a real repository and can be decrypted without a prompt. The
    /// repository can be a clone of `remote`'s.
    private func makeCoordinatorShowingAFolderWithOnePassword(ofAClone: Bool = false) async throws -> (PasswordsCoordinator, UINavigationController) {
        test.removeRepository()
        test = try await makeEnvironmentWithKeys()
        if ofAClone {
            let remote = try await makeEnvironmentWithKeys()
            self.remote = remote
            try await addTheOnlyPassword(to: remote)
            try await environment.passwordStore.cloneRepository(remoteRepoURL: remote.repositoryURL, branchName: "master")
        } else {
            try await addTheOnlyPassword(to: test)
        }
        let (coordinator, navigationController) = try makeCoordinator(inWindow: true)
        coordinator.progressPresenter = RecordingProgressPresenter()
        try coordinator.showFolder(XCTUnwrap(environment.passwordStore.fetchPasswordEntity(with: "email")))
        await waitUntil { navigationController.transitionCoordinator == nil }
        return (coordinator, navigationController)
    }

    private func makeCoordinatorShowingTheOnlyPasswordOfAFolder(ofAClone: Bool = false) async throws -> (PasswordsCoordinator, UINavigationController) {
        let (coordinator, navigationController) = try await makeCoordinatorShowingAFolderWithOnePassword(ofAClone: ofAClone)
        try coordinator.showPassword(XCTUnwrap(environment.passwordStore.fetchPasswordEntity(with: "email/work.gpg")))
        return (coordinator, navigationController)
    }

    private func makeEnvironmentWithKeys() async throws -> TestEnvironment {
        let test = TestEnvironment(withRepository: true)
        test.settings.isShowFolderOn = true
        test.settings.isRememberPGPPassphraseOn = true
        try await test.environment.pgpAgent.importKeys(publicArmoredKey: PGP_RSA2048_PUBLIC_KEY, privateArmoredKey: PGP_RSA2048_PRIVATE_KEY)
        test.keychain.add(string: "passforios", for: AppKeychain.getPGPKeyPassphraseKey(keyID: ""))
        return test
    }

    private func addTheOnlyPassword(to test: TestEnvironment) async throws {
        _ = try await test.environment.passwordStore.add(password: Password(name: "work", path: "email/work.gpg", plainText: "secret\n"))
    }

    /// Opens the edit form of the shown password and types a new password.
    private func editTheShownPassword(in navigationController: UINavigationController) async throws -> PasswordEditorModel {
        weak let detail = detailModel(of: navigationController.topViewController)
        await waitUntil { detail?.password != nil }
        detail?.edit()
        await waitUntil { self.editorModel(of: navigationController) != nil }
        let editor = try XCTUnwrap(editorModel(of: navigationController))
        editor.password = "typed"
        return editor
    }

    private func saveAnEditOfAPasswordChangedMeanwhile(in navigationController: UINavigationController) async throws {
        let editor = try await editTheShownPassword(in: navigationController)
        let store = environment.passwordStore
        let changed = Password(name: "work", path: "email/work.gpg", plainText: "")
        changed.updatePassword(name: "work", path: "email/work.gpg", plainText: "remote\n")
        _ = try await store.edit(passwordEntity: XCTUnwrap(store.fetchPasswordEntity(with: "email/work.gpg")), password: changed)
        editor.save()
    }

    private func deleteTheOnlyPassword() async throws {
        let work = try XCTUnwrap(environment.passwordStore.fetchPasswordEntity(with: "email/work.gpg"))
        try await environment.passwordStore.delete(passwordEntity: work)
        XCTAssertNil(environment.passwordStore.fetchPasswordEntity(with: "email"))
    }

    private func waitUntil(_ condition: @escaping () -> Bool) async {
        let met = expectation(for: NSPredicate { _, _ in condition() }, evaluatedWith: nil)
        await fulfillment(of: [met], timeout: 5)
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
