//
//  GitSignatureModelTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassStorage
import XCTest

@testable import Pass

@MainActor
final class GitSignatureModelTest: XCTestCase {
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

    func testStartsWithTheStoredSignature() {
        test.settings.gitSignatureName = "Alice"

        let model = GitSignatureModel(environment: test.environment)

        XCTAssertEqual(model.name, "Alice")
        XCTAssertEqual(model.email, "")
    }

    func testSaveStoresTheSignature() {
        let model = GitSignatureModel(environment: test.environment)
        var saved = false
        model.onSave = { saved = true }
        model.name = "Alice"
        model.email = "alice@example.com"

        model.save()

        XCTAssertTrue(saved)
        XCTAssertEqual(test.settings.gitSignatureName, "Alice")
        XCTAssertEqual(test.settings.gitSignatureEmail, "alice@example.com")
    }

    func testEmptyFieldsClearTheSignature() {
        test.settings.gitSignatureName = "Alice"
        test.settings.gitSignatureEmail = "alice@example.com"
        let model = GitSignatureModel(environment: test.environment)
        model.name = ""
        model.email = ""

        model.save()

        XCTAssertNil(test.settings.gitSignatureName)
        XCTAssertNil(test.settings.gitSignatureEmail)
    }

    func testInvalidSignatureIsNotSaved() {
        let model = GitSignatureModel(environment: test.environment)
        var saved = false
        model.onSave = { saved = true }
        model.name = "Alice <a>"

        model.save()

        XCTAssertFalse(saved)
        XCTAssertNil(test.settings.gitSignatureName)
        XCTAssertEqual(model.alert?.message, "InvalidNameOrEmail".localize())
    }
}
