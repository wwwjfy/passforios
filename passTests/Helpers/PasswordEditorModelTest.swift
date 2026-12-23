//
//  PasswordEditorModelTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassServices
import PassStorage
import XCTest

@testable import Pass

@MainActor
final class PasswordEditorModelTest: XCTestCase {
    private static let totp = "otpauth://totp/test?secret=JBSWY3DPEHPK3PXP"

    private var test: TestEnvironment!
    private var results: [PasswordEditorModel.Result] = []

    override func setUp() async throws {
        try await super.setUp()
        test = TestEnvironment()
        results = []
    }

    override func tearDown() async throws {
        test.removeRepository()
        test = nil
        try await super.tearDown()
    }

    private func makeModel(editing password: Password? = nil, namePrefix: String = "") -> PasswordEditorModel {
        let model = PasswordEditorModel(environment: test.environment, editing: password, namePrefix: namePrefix)
        model.onFinish = { [weak self] in self?.results.append($0) }
        return model
    }

    private func importKeys() async throws {
        try await test.environment.pgpAgent.importKeys(publicArmoredKey: PGP_RSA2048_PUBLIC_KEY, privateArmoredKey: PGP_RSA2048_PRIVATE_KEY)
    }

    private var savedPassword: Password? {
        guard results.count == 1, case let .save(password) = results[0] else {
            return nil
        }
        return password
    }

    func testAddStartsWithTheFolder() {
        let model = makeModel(namePrefix: "email/")

        XCTAssertEqual(model.name, "email/")
        XCTAssertEqual(model.password, "")
        XCTAssertEqual(model.additions, "")
        XCTAssertFalse(model.isEditing)
        XCTAssertEqual(model.title, "AddPassword".localize())
    }

    func testEditStartsWithThePassword() {
        let model = makeModel(editing: Password(name: "work", path: "email/work.gpg", plainText: "secret\nusername: alice\nnote: hi"))

        XCTAssertEqual(model.name, "email/work")
        XCTAssertEqual(model.password, "secret")
        XCTAssertEqual(model.additions, "username: alice\nnote: hi")
        XCTAssertTrue(model.isEditing)
        XCTAssertEqual(model.title, "EditPassword".localize())
    }

    func testPlainTextEndsWithANewline() {
        let model = makeModel()
        model.password = "secret"
        XCTAssertEqual(model.plainText, "secret\n")

        model.additions = "username: alice"
        XCTAssertEqual(model.plainText, "secret\nusername: alice\n")

        model.additions = "username: alice\n"
        XCTAssertEqual(model.plainText, "secret\nusername: alice\n")
    }

    func testNameAndPath() {
        let model = makeModel()
        model.name = "email/my work"

        let (name, path) = model.namePath()

        XCTAssertEqual(name, "my work")
        XCTAssertEqual(path, "email/my work.gpg")
    }

    func testNameProblems() {
        let model = makeModel()
        XCTAssertEqual(model.nameProblem(), "FillInName.".localize())
        model.name = "/github"
        XCTAssertEqual(model.nameProblem(), "RemovePrefix.".localize())
        model.name = "web/github"
        XCTAssertNil(model.nameProblem())
    }

    func testAddingNeedsAKey() {
        let model = makeModel()
        model.name = "github"

        model.save()

        XCTAssertEqual(model.alert?.title, "CannotAddPassword".localize())
        XCTAssertEqual(model.alert?.message, "PgpKeyNotSet.".localize())
        XCTAssertTrue(results.isEmpty)
    }

    func testAddingSavesANewPassword() async throws {
        try await importKeys()
        let model = makeModel(namePrefix: "web/")
        model.name += "github"
        model.password = "secret"
        model.additions = "username: octocat"

        model.save()

        let password = try XCTUnwrap(savedPassword)
        XCTAssertEqual(password.name, "github")
        XCTAssertEqual(password.path, "web/github.gpg")
        XCTAssertEqual(password.plainText, "secret\nusername: octocat\n")
    }

    func testAnInvalidNameIsNotSaved() async throws {
        try await importKeys()
        let model = makeModel()

        model.save()

        XCTAssertEqual(model.alert?.title, "CannotSave".localize())
        XCTAssertEqual(model.alert?.message, "FillInName.".localize())
        XCTAssertTrue(results.isEmpty)
    }

    func testEditingUpdatesThePassword() {
        let original = Password(name: "github", path: "github.gpg", plainText: "secret\n")
        let model = makeModel(editing: original)
        model.name = "web/github"
        model.password = "changed"

        model.save()

        let password = savedPassword
        XCTAssertTrue(password === original)
        XCTAssertEqual(original.path, "web/github.gpg")
        XCTAssertEqual(original.plainText, "changed\n")
        XCTAssertNotEqual(original.changed, 0)
    }

    func testEditingWithoutChangesKeepsThePasswordUnchanged() {
        let original = Password(name: "github", path: "github.gpg", plainText: "secret\n")
        let model = makeModel(editing: original)

        model.save()

        XCTAssertTrue(savedPassword === original)
        XCTAssertEqual(original.changed, 0)
    }

    func testGeneratingShowsTheSettingsAndReplacesThePassword() {
        let model = makeModel()
        model.password = "old"

        model.generate()

        XCTAssertTrue(model.showsGeneratorSettings)
        XCTAssertNotEqual(model.password, "old")
        XCTAssertEqual(model.password.count, model.generator.limitedLength)
        XCTAssertNil(model.alert)
    }

    func testGeneratingAsksBeforeReplacingAnOTPSetting() throws {
        let model = makeModel()
        model.password = Self.totp

        model.generate()

        let alert = try XCTUnwrap(model.alert)
        XCTAssertEqual(alert.title, "Overwrite?".localize())
        XCTAssertEqual(model.password, Self.totp)
        alert.actions[0].perform()
        XCTAssertNotEqual(model.password, Self.totp)
    }

    func testChangingTheGeneratorRegeneratesAndIsKept() {
        test.settings.passwordGenerator = PasswordGenerator(length: 15, groups: 4)
        let model = makeModel()

        model.length = 20
        XCTAssertEqual(model.generator.length, 20)
        XCTAssertEqual(model.password.count, 20)

        model.groups = 3
        XCTAssertEqual(model.generator.groups, 3)
        model.groups = 4
        XCTAssertEqual(model.generator.groups, 3, "20 + 1 is not a multiple of 4")

        model.useSpecialSymbols = false
        XCTAssertFalse(model.password.contains { "!\"#$%&'()*+,./:;<=>?@[\\]^_`{|}~".contains($0) })

        model.flavor = .xkcd
        XCTAssertEqual(model.lengthLimits.max, 5)
        XCTAssertEqual(model.length, 5)

        model.saveGeneratorSettings()
        XCTAssertEqual(test.settings.passwordGenerator.flavor, .xkcd)
        XCTAssertEqual(test.settings.passwordGenerator.length, 20)
        XCTAssertFalse(test.settings.passwordGenerator.useSpecialSymbols)
    }

    func testEditingThePasswordShowsTheGeneratorSettings() {
        let model = makeModel()
        XCTAssertFalse(model.showsGeneratorSettings)

        model.passwordEditingBegan()
        XCTAssertTrue(model.showsGeneratorSettings)

        model.toggleGeneratorSettings()
        XCTAssertFalse(model.showsGeneratorSettings)
    }

    func testScannedOTPCodes() {
        XCTAssertTrue(PasswordEditorModel.checkScannedOTP(Self.totp).accepted)
        XCTAssertEqual(PasswordEditorModel.checkScannedOTP(Self.totp).message, "ValidTokenUrl".localize())
        XCTAssertFalse(PasswordEditorModel.checkScannedOTP("https://example.com").accepted)

        let model = makeModel()
        model.insertScannedOTP(Self.totp)
        XCTAssertEqual(model.additions, Self.totp)

        model.additions = "note: hi\n  "
        model.insertScannedOTP(Self.totp)
        XCTAssertEqual(model.additions, "note: hi\n\(Self.totp)")
    }

    func testDeletingNeedsAConfirmation() throws {
        let model = makeModel(editing: Password(name: "github", path: "github.gpg", plainText: "secret\n"))

        model.requestDeletion()
        XCTAssertTrue(results.isEmpty)
        let alert = try XCTUnwrap(model.alert)
        XCTAssertEqual(alert.title, "DeletePassword?".localize())
        XCTAssertEqual(alert.actions.map(\.title), ["Delete".localize(), "Cancel".localize()])

        alert.actions[0].perform()
        guard results.count == 1, case .delete = results[0] else {
            XCTFail("not deleted: \(results)")
            return
        }
    }

    func testTheFormFinishesOnce() throws {
        let model = makeModel(editing: Password(name: "github", path: "github.gpg", plainText: "secret\n"))
        model.password = "changed"

        model.save()
        model.save()
        model.cancel()
        model.requestDeletion()
        try XCTUnwrap(model.alert?.actions.first).perform()

        XCTAssertEqual(results.count, 1)
        guard case .save = results.first else {
            XCTFail("not saved: \(results)")
            return
        }
    }

    func testCancel() {
        let model = makeModel()

        model.cancel()

        guard results.count == 1, case .cancel = results[0] else {
            XCTFail("not cancelled: \(results)")
            return
        }
    }
}
