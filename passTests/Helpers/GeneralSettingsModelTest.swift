//
//  GeneralSettingsModelTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassStorage
import XCTest

@testable import Pass

@MainActor
final class GeneralSettingsModelTest: XCTestCase {
    private var test: TestEnvironment!

    override func setUp() async throws {
        try await super.setUp()
        test = TestEnvironment()
    }

    override func tearDown() async throws {
        test.removeRepository()
        test = nil
        try await super.tearDown()
    }

    func testStartsWithTheStoredSettings() {
        test.settings.isShowFolderOn = false
        test.settings.autoCopyOTP = true

        let model = GeneralSettingsModel(environment: test.environment)

        XCTAssertFalse(model.isShowFolderOn)
        XCTAssertTrue(model.autoCopyOTP)
    }

    func testSwitchesWriteTheSettings() {
        let model = GeneralSettingsModel(environment: test.environment)

        model.isEnableGPGIDOn = true
        model.isHideUnknownOn = true
        model.isHideOTPOn = true
        model.autoCopyOTP = true
        model.isShowFolderOn = false

        XCTAssertTrue(test.settings.isEnableGPGIDOn)
        XCTAssertTrue(test.settings.isHideUnknownOn)
        XCTAssertTrue(test.settings.isHideOTPOn)
        XCTAssertTrue(test.settings.autoCopyOTP)
        XCTAssertFalse(test.settings.isShowFolderOn)
    }

    func testShowFoldersTellsThePasswordList() {
        let model = GeneralSettingsModel(environment: test.environment)
        expectation(forNotification: .passwordDisplaySettingChanged, object: nil)

        model.isShowFolderOn.toggle()

        waitForExpectations(timeout: 1)
    }

    func testHideFieldsTellsThePasswordDetail() {
        let model = GeneralSettingsModel(environment: test.environment)
        expectation(forNotification: .passwordDetailDisplaySettingChanged, object: nil).expectedFulfillmentCount = 2

        model.isHideUnknownOn.toggle()
        model.isHideOTPOn.toggle()

        waitForExpectations(timeout: 1)
    }

    func testForgettingPGPPassphrasesRemovesThem() {
        test.settings.isRememberPGPPassphraseOn = true
        test.keychain.add(string: "secret", for: AppKeychain.getPGPKeyPassphraseKey(keyID: "A"))
        test.keychain.add(string: "other", for: Globals.gitPassword)
        let model = GeneralSettingsModel(environment: test.environment)

        model.isRememberPGPPassphraseOn = false

        XCTAssertFalse(test.settings.isRememberPGPPassphraseOn)
        XCTAssertNil(test.keychain.get(for: AppKeychain.getPGPKeyPassphraseKey(keyID: "A")))
        XCTAssertEqual(test.keychain.get(for: Globals.gitPassword), "other")
    }

    func testForgettingGitCredentialsRemovesThem() {
        test.settings.isRememberGitCredentialPassphraseOn = true
        test.environment.passwordStore.gitPassword = "password"
        test.environment.passwordStore.gitSSHPrivateKeyPassphrase = "passphrase"
        let model = GeneralSettingsModel(environment: test.environment)

        model.isRememberGitCredentialPassphraseOn = false

        XCTAssertFalse(test.settings.isRememberGitCredentialPassphraseOn)
        XCTAssertNil(test.environment.passwordStore.gitPassword)
        XCTAssertNil(test.environment.passwordStore.gitSSHPrivateKeyPassphrase)
    }

    func testTurningOnKeepsRememberedSecrets() {
        test.settings.isRememberPGPPassphraseOn = false
        test.keychain.add(string: "secret", for: AppKeychain.getPGPKeyPassphraseKey(keyID: "A"))
        let model = GeneralSettingsModel(environment: test.environment)

        model.isRememberPGPPassphraseOn = true

        XCTAssertEqual(test.keychain.get(for: AppKeychain.getPGPKeyPassphraseKey(keyID: "A")), "secret")
    }

    func testExplanations() {
        let model = GeneralSettingsModel(environment: test.environment)

        model.explainHideOTP()
        XCTAssertEqual(model.alert?.title, "HideOtpFields".localize())
        XCTAssertTrue(model.alert?.message.contains(Constants.OTP_KEYWORDS[0]) == true)
        model.explainHideUnknown()
        XCTAssertEqual(model.alert?.message, "HideUnknownFieldsExplanation.".localize())
        model.explainAutoCopyOTP()
        XCTAssertEqual(model.alert?.message, "AutoCopyOTPExplanation.".localize())
    }
}
