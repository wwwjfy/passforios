//
//  SmokeTests.swift
//  passUITests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import XCTest

@MainActor
final class SmokeTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
        app = try TestModeApp.launch()
        app.navigationBars["Password Store"].waitToExist()
    }

    override func tearDown() async throws {
        app.terminate()
        app = nil
        try await super.tearDown()
    }

    func testLaunchShowsPasswordListWithoutPasscodeLock() {
        entry("github").waitToExist()
        XCTAssertTrue(entry("email").exists)
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)

        app.tabBars.buttons["Settings"].tap()
        let passcodeCell = app.cells.containing(.staticText, identifier: "Passcode Lock").firstMatch
        passcodeCell.waitToExist()
        XCTAssertTrue(passcodeCell.staticTexts["Off"].exists)
    }

    func testOpenPasswordShowsFields() {
        entry("github").tap()
        app.staticTexts["octocat"].waitToExist()
        XCTAssertTrue(app.staticTexts["https://github.com"].exists)
        XCTAssertTrue(app.staticTexts["username"].exists)
        XCTAssertFalse(app.staticTexts["github-secret"].exists)

        app.staticTexts["••••••••••••"].tap()
        app.menuItems["Copy"].waitToExist()
        app.menuItems["Reveal"].tap()
        app.staticTexts["github-secret"].waitToExist()
    }

    func testOpenPasswordInFolder() {
        entry("email").tap()
        entry("work").tap()
        app.staticTexts["alice@example.com"].waitToExist()

        let titleCell = app.cells.containing(.staticText, identifier: "email").firstMatch
        XCTAssertTrue(titleCell.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'work'")).firstMatch.isHittable)
        XCTAssertTrue(titleCell.staticTexts["email"].isHittable)
        XCTAssertFalse(titleCell.images.firstMatch.exists)
    }

    func testAddPasswordCancel() {
        app.navigationBars["Password Store"].buttons["add"].tap()
        let cancel = app.navigationBars.buttons["Cancel"]
        cancel.waitToExist()
        XCTAssertTrue(app.textFields.firstMatch.exists)
        cancel.tap()
        entry("github").waitToExist()
        XCTAssertEqual(app.tables.firstMatch.cells.count, 2)
    }

    func testAddPasswordShowsItInTheList() {
        app.navigationBars["Password Store"].buttons["add"].tap()
        let name = app.textFields.firstMatch
        name.waitToExist()
        name.tap()
        name.typeText("added")
        app.navigationBars.buttons["Save"].tap()

        entry("added").waitToExist()
        XCTAssertTrue(entry("github").exists)
    }

    func testEraseEmptiesTheListAndSettings() {
        app.tabBars.buttons["Settings"].tap()
        let keyCell = app.cells.containing(.staticText, identifier: "PGP Key").firstMatch
        keyCell.waitToExist()
        XCTAssertFalse(keyCell.staticTexts["Not Set"].exists)

        app.cells.staticTexts["Advanced"].tap()
        app.cells.staticTexts["Erase All Password Store Data"].tap()
        let alert = app.alerts.firstMatch
        alert.waitToExist()
        alert.buttons["Erase Password Store Data"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        app.navigationBars.buttons["BackButton"].tap()

        keyCell.staticTexts["Not Set"].waitToExist()
        app.tabBars.buttons["Passwords"].tap()
        XCTAssertTrue(entry("github").waitForNonExistence(timeout: 5))
    }

    func testEditPasswordCancel() {
        entry("github").tap()
        app.navigationBars.buttons["Edit"].tap()
        let editor = app.navigationBars["Edit Password"]
        editor.waitToExist()
        XCTAssertEqual(app.textFields.firstMatch.value as? String, "github")
        editor.buttons["Cancel"].tap()
        app.staticTexts["octocat"].waitToExist()
        XCTAssertFalse(editor.exists)
    }

    func testAddPasswordInFolderStartsWithTheFolder() {
        entry("email").tap()
        app.navigationBars["email"].buttons["add"].tap()
        let name = app.textFields.firstMatch
        name.waitToExist()
        XCTAssertEqual(name.value as? String, "email/")
        app.navigationBars.buttons["Cancel"].tap()
        entry("work").waitToExist()
    }

    func testEditPasswordSaveShowsTheChange() {
        entry("github").tap()
        app.navigationBars.buttons["Edit"].tap()
        let editor = app.navigationBars["Edit Password"]
        editor.waitToExist()
        let name = app.textFields.firstMatch
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10) + "github-new")
        XCTAssertEqual(name.value as? String, "github-new")
        editor.buttons["Save"].tap()

        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'github-new'")).firstMatch.waitToExist()
        XCTAssertTrue(app.staticTexts["octocat"].exists)
        app.navigationBars.buttons["BackButton"].tap()
        entry("github-new").waitToExist()
    }

    func testShowRawPasswordAndGoBack() {
        entry("github").tap()
        app.staticTexts["Show Raw"].tap()
        let raw = app.navigationBars["github"]
        raw.waitToExist()
        XCTAssertTrue((app.textViews.firstMatch.value as? String)?.hasPrefix("github-secret") == true)
        raw.buttons["Back"].tap()

        XCTAssertTrue(raw.waitForNonExistence(timeout: 5))
        app.staticTexts["octocat"].waitToExist()
    }

    func testDeletePasswordRemovesItFromTheList() {
        entry("github").tap()
        app.navigationBars.buttons["Edit"].tap()
        app.navigationBars["Edit Password"].waitToExist()
        let delete = app.cells.staticTexts["Delete Password"]
        app.tables.firstMatch.swipeUp()
        delete.waitToExist()
        delete.tap()
        let alert = app.alerts.firstMatch
        alert.waitToExist()
        alert.buttons["Delete"].tap()

        app.navigationBars["Password Store"].waitToExist()
        XCTAssertTrue(entry("github").waitForNonExistence(timeout: 5))
        XCTAssertTrue(entry("email").exists)
    }

    func testSettingsScreensOpen() {
        app.tabBars.buttons["Settings"].tap()
        app.navigationBars["Settings"].waitToExist()

        for (row, screenElement) in [
            ("General", app.switches.firstMatch),
            ("Password Repository", app.textFields.firstMatch),
            ("Advanced", app.cells.firstMatch),
            ("About", app.cells.firstMatch),
        ] {
            app.cells.staticTexts[row].tap()
            let back = app.navigationBars.buttons["BackButton"]
            back.waitToExist()
            screenElement.waitToExist()
            back.tap()
            app.navigationBars["Settings"].waitToExist()
        }

        app.cells.staticTexts["PGP Key"].tap()
        dismissActionSheet()

        app.cells.staticTexts["Passcode Lock"].tap()
        dismissAlert()
        XCTAssertTrue(app.cells.containing(.staticText, identifier: "Passcode Lock").staticTexts["Off"].exists)
    }

    /// List entries carry a sync marker ("↻ github"), so match on the end of the label.
    private func entry(_ name: String) -> XCUIElement {
        app.tables.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", " " + name)).firstMatch
    }

    private func dismissAlert() {
        let alert = app.alerts.firstMatch
        alert.waitToExist()
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
    }

    /// Action sheets show as popovers without a Cancel button, so tap outside.
    private func dismissActionSheet() {
        let sheet = app.sheets.firstMatch
        sheet.waitToExist()
        app.otherElements["PopoverDismissRegion"].firstMatch.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
    }
}
