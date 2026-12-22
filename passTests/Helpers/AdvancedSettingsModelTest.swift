//
//  AdvancedSettingsModelTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassStorage
import XCTest

@testable import Pass

@MainActor
final class AdvancedSettingsModelTest: XCTestCase {
    private struct ClearFailed: Error {}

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

    private func makeModel(clear: @escaping () async throws -> Void = {}) -> AdvancedSettingsModel {
        AdvancedSettingsModel(environment: test.environment, progressPresenter: progress, clearCredentialIdentities: clear)
    }

    func testEncryptInArmoredWritesTheSetting() {
        test.settings.encryptInArmored = false
        let model = makeModel()
        XCTAssertFalse(model.encryptInArmored)

        model.encryptInArmored = true

        XCTAssertTrue(test.settings.encryptInArmored)
    }

    func testGitSignatureIsNotSetWithoutNameAndEmail() {
        XCTAssertNil(makeModel().gitSignature)
    }

    func testGitSignatureFollowsTheSettings() {
        let model = makeModel()
        test.settings.gitSignatureName = "Alice"
        test.settings.gitSignatureEmail = "alice@example.com"

        model.refreshGitSignature()

        XCTAssertEqual(model.gitSignature, "Alice <alice@example.com>")
    }

    func testEraseResetsTheStoreAndReports() async {
        test.settings.gitSignatureName = "Alice"
        let model = makeModel()
        var reset = false
        model.onStoreReset = { reset = true }

        await model.erase()

        XCTAssertTrue(reset)
        XCTAssertNil(test.settings.gitSignatureName)
        XCTAssertEqual(progress.calls, [.show("Erasing...".localize()), .success("Done".localize()), .dismiss(1, hasCompletion: false)])
    }

    func testFailedDiscardShowsTheErrorAndStays() async {
        let model = makeModel()
        var reset = false
        model.onStoreReset = { reset = true }

        await model.discardLocalChanges()

        XCTAssertFalse(reset)
        XCTAssertEqual(model.alert?.title, "Error".localize())
        XCTAssertEqual(progress.calls, [.show("Resetting...".localize()), .dismiss(0, hasCompletion: false)])
    }

    func testClearSuggestions() async {
        var cleared = false
        await makeModel { cleared = true }.clearSuggestions()

        XCTAssertTrue(cleared)
        XCTAssertEqual(progress.calls.first, .success("Done".localize()))
    }

    func testClearSuggestionsFailure() async {
        await makeModel { throw ClearFailed() }.clearSuggestions()

        XCTAssertEqual(progress.calls.first, .error("FailedToClearQuickTypeSuggestions".localize(ClearFailed())))
    }
}
