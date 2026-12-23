//
//  SettingsModelTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassStorage
import XCTest

@testable import Pass

@MainActor
final class SettingsModelTest: XCTestCase {
    private struct BrokenKeyImporter: PGPKeyImporter {
        static let keySource = KeySource.armor
        static let label = "test"

        func isReadyToUse() -> Bool {
            true
        }

        func readKeys() -> (publicKey: String, privateKey: String?) {
            ("not a key", nil)
        }
    }

    private struct RemindingKeyImporter: PGPKeyImporter {
        static let keySource = KeySource.url
        static let label = "test"

        let reminderAfterImport: MessageAlert? = MessageAlert(title: "Remember", message: "Remove the key")

        func isReadyToUse() -> Bool {
            true
        }

        func readKeys() -> (publicKey: String, privateKey: String?) {
            (PGP_RSA2048_PUBLIC_KEY, PGP_RSA2048_PRIVATE_KEY)
        }
    }

    private var test: TestEnvironment!
    private let progress = RecordingProgressPresenter()

    override func setUp() async throws {
        try await super.setUp()
        test = TestEnvironment()
    }

    override func tearDown() async throws {
        test.removeRepository()
        test = nil
        try await super.tearDown()
    }

    private func makeModel(supportsYubiKey: Bool = false) -> SettingsModel {
        SettingsModel(environment: test.environment, progressPresenter: progress, supportsYubiKey: supportsYubiKey)
    }

    func testHostOfGitURLs() {
        XCTAssertEqual(SettingsModel.host(of: URL(string: "https://example.com/repo.git")!), "example.com")
        XCTAssertEqual(SettingsModel.host(of: URL(string: "git@example.org/repo.git")!), "example.org")
    }

    func testPGPKeyLabel() {
        XCTAssertEqual(SettingsModel.pgpKeyLabel(keyIDs: [], isYubiKeyEnabled: false), "NotSet".localize())
        XCTAssertEqual(SettingsModel.pgpKeyLabel(keyIDs: ["ABCD"], isYubiKeyEnabled: false), "ABCD")
        XCTAssertEqual(SettingsModel.pgpKeyLabel(keyIDs: ["A", "B"], isYubiKeyEnabled: true), "Multiple+YubiKey")
    }

    func testShowsTheStoredServerAndPasscode() {
        test.settings.gitURL = URL(string: "https://example.com/repo.git")!
        test.environment.passcodeLock.save(passcode: "1234")

        let model = makeModel()

        XCTAssertEqual(model.passwordRepositoryHost, "example.com")
        XCTAssertTrue(model.hasPasscode)
    }

    func testErasingTheStoreRefreshes() async {
        test.environment.passcodeLock.save(passcode: "1234")
        let model = makeModel()
        XCTAssertTrue(model.hasPasscode)

        await test.environment.passwordStore.erase()

        let refreshed = expectation(for: NSPredicate { _, _ in MainActor.assumeIsolated { !model.hasPasscode } }, evaluatedWith: nil)
        await fulfillment(of: [refreshed], timeout: 5)
    }

    func testNewPasscodeNeedsFourMatchingCharacters() {
        let model = makeModel()
        model.selectPasscodeLock()
        XCTAssertTrue(model.setsPasscode)

        model.passcode = "123"
        model.passcodeConfirmation = "123"
        XCTAssertFalse(model.isNewPasscodeValid)
        model.passcode = "1234"
        XCTAssertFalse(model.isNewPasscodeValid)
        model.passcodeConfirmation = "1234"
        XCTAssertTrue(model.isNewPasscodeValid)

        model.saveNewPasscode()

        XCTAssertTrue(model.hasPasscode)
        XCTAssertTrue(test.environment.passcodeLock.check(passcode: "1234"))
        XCTAssertEqual(model.passcode, "")
    }

    func testInvalidPasscodeIsNotSaved() {
        let model = makeModel()
        model.passcode = "1234"
        model.passcodeConfirmation = "4321"

        model.saveNewPasscode()

        XCTAssertFalse(test.environment.passcodeLock.hasPasscode)
    }

    func testWithAPasscodeOffersToChangeOrRemoveIt() {
        test.environment.passcodeLock.save(passcode: "1234")
        let model = makeModel()

        model.selectPasscodeLock()

        XCTAssertTrue(model.showsPasscodeActions)
        XCTAssertFalse(model.setsPasscode)
    }

    func testRemovingThePasscodeAsksForItFirst() {
        test.environment.passcodeLock.save(passcode: "1234")
        let model = makeModel()
        var confirm: (() -> Void)?
        model.confirmPasscode = { confirm = $0 }

        model.removePasscode()
        XCTAssertTrue(test.environment.passcodeLock.hasPasscode)
        confirm?()

        XCTAssertFalse(test.environment.passcodeLock.hasPasscode)
        XCTAssertFalse(model.hasPasscode)
    }

    func testChangingThePasscodeAsksForItFirst() {
        test.environment.passcodeLock.save(passcode: "1234")
        let model = makeModel()
        var confirm: (() -> Void)?
        model.confirmPasscode = { confirm = $0 }

        model.changePasscode()
        XCTAssertFalse(model.setsPasscode)
        confirm?()

        XCTAssertTrue(model.setsPasscode)
        XCTAssertTrue(test.environment.passcodeLock.check(passcode: "1234"))
    }

    func testChangingThePasscodeStopsWhenTheStoreWasErasedInstead() async {
        test.environment.passcodeLock.save(passcode: "1234")
        let model = makeModel()
        var confirm: (() -> Void)?
        model.confirmPasscode = { confirm = $0 }

        model.changePasscode()
        await test.environment.passwordStore.erase()
        confirm?()

        XCTAssertFalse(model.setsPasscode)
    }

    func testSettingAFirstPasscodeAsksForNothing() {
        let model = makeModel()
        model.confirmPasscode = { _ in XCTFail("There is no passcode to ask for") }

        model.selectPasscodeLock()

        XCTAssertTrue(model.setsPasscode)
    }

    func testBrokenKeysShowAnErrorAndKeepTheKeySource() async {
        test.settings.pgpKeySource = .url
        let model = makeModel()

        await model.savePGPKey(using: BrokenKeyImporter())

        XCTAssertEqual(model.alert?.title, "Error".localize())
        XCTAssertEqual(test.settings.pgpKeySource, .url)
        XCTAssertEqual(progress.calls.prefix(2), [.appearance(.light), .show("FetchingPgpKey".localize())])
        XCTAssertEqual(progress.calls.last, .dismiss(0, hasCompletion: false))
    }

    func testTheListShowsTheImportersReminderAfterAnImport() async {
        let model = makeModel()

        await model.savePGPKey(using: RemindingKeyImporter())

        XCTAssertEqual(model.alert?.title, "Remember")
        XCTAssertEqual(model.alert?.message, "Remove the key")
        XCTAssertEqual(test.settings.pgpKeySource, .url)
        XCTAssertTrue(progress.calls.contains(.success("Success".localize())))
    }

    func testURLAndFileImportsRemindToRemoveTheKey() {
        XCTAssertEqual(PGPKeyURLImportModel(environment: test.environment).reminderAfterImport?.message, "RememberToRemoveKeyFromServer.".localize())
        XCTAssertEqual(PGPKeyFileImportModel(environment: test.environment).reminderAfterImport?.message, "RememberToRemoveKeyFromLocation.".localize())
        XCTAssertNil(PGPKeyArmorImportModel(environment: test.environment).reminderAfterImport)
    }

    func testRemovingPGPKeys() async {
        test.keychain.add(string: "public", for: PGPKey.PUBLIC.getKeychainKey())
        test.keychain.add(string: "secret", for: AppKeychain.getPGPKeyPassphraseKey(keyID: "A"))
        let model = makeModel()
        XCTAssertTrue(model.canRemovePGPKeys)

        await model.removePGPKeys()

        XCTAssertFalse(test.keychain.contains(key: PGPKey.PUBLIC.getKeychainKey()))
        XCTAssertNil(test.keychain.get(for: AppKeychain.getPGPKeyPassphraseKey(keyID: "A")))
        XCTAssertNil(test.settings.pgpKeySource)
        XCTAssertFalse(model.canRemovePGPKeys)
        XCTAssertEqual(model.pgpKey, "NotSet".localize())
    }

    func testYubiKey() async {
        XCTAssertFalse(makeModel().offersYubiKey)
        let model = makeModel(supportsYubiKey: true)
        XCTAssertTrue(model.offersYubiKey)

        model.toggleYubiKey()
        await model.refreshPGPKey()

        XCTAssertTrue(test.settings.isYubiKeyEnabled)
        XCTAssertEqual(model.pgpKey, "NotSet".localize() + "+YubiKey")
    }
}
