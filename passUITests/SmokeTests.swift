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
        XCUIDevice.shared.orientation = .portrait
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

        app.cells.containing(.staticText, identifier: "••••••••••••").firstMatch.tap()
        app.buttons["Copy"].waitToExist()
        app.buttons.matching(NSPredicate(format: "label == 'Reveal' AND identifier != 'toggleReveal'")).firstMatch.tap()
        app.staticTexts["github-secret"].waitToExist()

        app.buttons["toggleReveal"].tap()
        app.staticTexts["••••••••••••"].waitToExist()
    }

    func testRevealIconKeepsPasswordVisible() {
        entry("github").tap()
        let toggle = app.buttons["toggleReveal"]
        toggle.waitToExist()
        let concealedFrame = toggle.frame

        toggle.tap()
        let secret = app.staticTexts["github-secret"]
        secret.waitToExist()
        XCTAssertGreaterThan(secret.frame.width, 0)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(secret.frame))
        XCTAssertFalse(secret.frame.intersects(toggle.frame))
        XCTAssertLessThanOrEqual(toggle.frame.width, concealedFrame.width + 1)
        XCTAssertLessThanOrEqual(toggle.frame.height, concealedFrame.height + 1)
    }

    func testDetailHasAReadableWidthAndKeepsTheRevealedPasswordInLandscape() {
        entry("github").tap()
        app.buttons["toggleReveal"].waitToExist()
        app.buttons["toggleReveal"].tap()
        let secret = app.staticTexts["github-secret"]
        secret.waitToExist()

        rotate(to: .landscapeLeft)
        XCTAssertTrue(secret.exists)
        let row = app.cells.containing(.staticText, identifier: "octocat").firstMatch
        XCTAssertLessThanOrEqual(row.frame.width, 673)
        XCTAssertEqual(row.frame.midX, app.windows.firstMatch.frame.midX, accuracy: 1)

        rotate(to: .portrait)
        XCTAssertTrue(secret.exists)
    }

    func testTapBesideTheRevealIconRevealsThePassword() {
        entry("github").tap()
        let toggle = app.buttons["toggleReveal"]
        toggle.waitToExist()
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: -20, dy: 0)).tap()

        app.staticTexts["github-secret"].waitToExist()
        XCTAssertFalse(app.buttons["Copy"].exists)
    }

    /// The arrows fill 70 % of the image, so they are 14 pt wide in an image of 20 pt.
    func testNextHOTPIconHasTheFixedSize() throws {
        entry("email").tap()
        entry("hotp").tap()
        let next = app.buttons["Next Password"].firstMatch
        next.waitToExist()

        let image = try XCTUnwrap(next.screenshot().image.cgImage)
        let icon = try XCTUnwrap(inkFrame(in: image))
        let pointsPerPixel = next.frame.width / CGFloat(image.width)
        XCTAssertEqual(icon.width * pointsPerPixel, 14, accuracy: 1)
        XCTAssertEqual(icon.height * pointsPerPixel, 14, accuracy: 1.5)
    }

    func testTapBesideTheNextHOTPIconAdvancesTheCounter() {
        entry("email").tap()
        entry("hotp").tap()
        let next = app.buttons["Next Password"].firstMatch
        next.waitToExist()
        next.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: -13, dy: 0)).tap()

        app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'counter=2'")).firstMatch.waitToExist()
        XCTAssertFalse(app.buttons["Copy"].exists)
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

    /// Centered lines would leave the left edge of the wrapped URL's last line blank.
    func testWrappedFieldValueIsLeftAligned() throws {
        entry("email").tap()
        entry("work").tap()
        let url = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'https://login.example.com'")).firstMatch
        url.waitToExist()
        XCTAssertGreaterThan(url.frame.height, 2 * app.staticTexts["alice@example.com"].frame.height)

        let image = try XCTUnwrap(url.screenshot().image.cgImage)
        let lastLine = CGRect(x: 0, y: image.height * 4 / 5, width: image.width / 10, height: image.height / 5)
        XCTAssertTrue(try hasInk(in: image, rect: lastLine))
    }

    func testAddPasswordCancel() {
        app.navigationBars["Password Store"].buttons["add"].tap()
        let cancel = app.navigationBars.buttons["Cancel"]
        cancel.waitToExist()
        XCTAssertTrue(app.textFields.firstMatch.exists)
        cancel.tap()
        entry("github").waitToExist()
        XCTAssertEqual(app.collectionViews.firstMatch.cells.count, 2)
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

    func testAddDuplicateShowsError() {
        app.navigationBars["Password Store"].buttons["add"].tap()
        let name = app.textFields.firstMatch
        name.waitToExist()
        name.tap()
        name.typeText("github")
        app.navigationBars.buttons["Save"].tap()

        app.alerts["Error"].waitToExist()
    }

    func testEraseEmptiesTheListAndSettings() {
        app.tabBars.buttons["Settings"].tap()
        let keyCell = app.cells.containing(.staticText, identifier: "PGP Key").firstMatch
        keyCell.waitToExist()
        XCTAssertFalse(keyCell.staticTexts["Not Set"].exists)

        app.cells.staticTexts["Advanced"].tap()
        app.buttons["Erase All Password Store Data"].tap()
        let alert = app.alerts.firstMatch
        alert.waitToExist()
        alert.buttons["Erase Password Store Data"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Advanced"].waitForNonExistence(timeout: 5))
        app.navigationBars["Settings"].waitToExist()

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

    func testSwipingTheEditFormDownCancelsIt() {
        entry("github").tap()
        app.navigationBars.buttons["Edit"].tap()
        let editor = app.navigationBars["Edit Password"]
        editor.waitToExist()
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))

        app.navigationBars.buttons["Edit"].tap()
        editor.waitToExist()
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
        app.buttons["Show Raw"].tap()
        let raw = app.navigationBars["github"]
        raw.waitToExist()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'github-secret'")).firstMatch.exists)
        raw.buttons["Back"].tap()

        XCTAssertTrue(raw.waitForNonExistence(timeout: 5))
        app.staticTexts["octocat"].waitToExist()
    }

    func testDeletePasswordRemovesItFromTheList() {
        entry("github").tap()
        app.navigationBars.buttons["Edit"].tap()
        app.navigationBars["Edit Password"].waitToExist()
        let delete = app.buttons["Delete Password"]
        app.collectionViews.firstMatch.swipeUp()
        delete.waitToExist()
        delete.tap()
        let alert = app.alerts.firstMatch
        alert.waitToExist()
        alert.buttons["Delete"].tap()

        app.navigationBars["Password Store"].waitToExist()
        XCTAssertTrue(entry("github").waitForNonExistence(timeout: 5))
        XCTAssertTrue(entry("email").exists)
    }

    func testGeneratingAPasswordShowsTheGeneratorSettings() {
        app.navigationBars["Password Store"].buttons["add"].tap()
        app.navigationBars["Add Password"].waitToExist()
        XCTAssertFalse(app.staticTexts["Length"].exists)

        app.buttons["Generate Password"].tap()

        app.staticTexts["Length"].waitToExist()
        let password = app.textFields.element(boundBy: 1)
        XCTAssertEqual((password.value as? String)?.count, 15)
        app.buttons["Generator Settings"].tap()
        XCTAssertTrue(app.staticTexts["Length"].waitForNonExistence(timeout: 5))
        app.navigationBars.buttons["Cancel"].tap()
    }

    func testSearchFindsPasswordsInFolders() {
        entry("github").waitToExist()
        let search = app.searchFields.firstMatch
        search.tap()
        XCTAssertTrue(app.buttons["Current"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["All"].exists)
        search.typeText("work")

        entry("work").waitToExist()
        XCTAssertFalse(entry("github").exists)
        XCTAssertEqual(app.collectionViews.firstMatch.cells.count, 1)

        app.navigationBars.buttons["Close"].tap()
        entry("github").waitToExist()
        XCTAssertTrue(entry("email").exists)
        XCTAssertFalse(entry("work").exists)
    }

    /// The copy message is gone before queries finish waiting for the app to be idle, so read the tree right away.
    func testLongPressCopiesThePassword() {
        let github = entry("github")
        github.waitToExist()
        github.press(forDuration: 0.8)

        let showsCopied = (0 ..< 20).contains { _ in
            if app.debugDescription.contains("Password copied.") {
                return true
            }
            usleep(250_000)
            return false
        }
        XCTAssertTrue(showsCopied)
        XCTAssertTrue(app.navigationBars["Password Store"].exists)
        XCTAssertFalse(app.navigationBars.buttons["Password Store, Actions Menu"].exists)
    }

    func testPullToRefreshSyncs() {
        let github = entry("github")
        github.waitToExist()
        github.press(forDuration: 0.1, thenDragTo: app.tabBars.firstMatch)

        let alert = app.alerts["Error"]
        XCTAssertTrue(alert.waitForExistence(timeout: 15))
        alert.buttons.firstMatch.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        entry("github").waitToExist()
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

    func testSettingsPagesOpen() {
        app.tabBars.buttons["Settings"].tap()
        app.cells.staticTexts["General"].tap()
        app.cells.staticTexts["About Repository"].tap()
        app.navigationBars["About Repository"].waitToExist()
        app.cells.staticTexts["Commit Logs"].tap()
        app.navigationBars["Recent Commit Log"].waitToExist()
        goBack(to: "About Repository")
        goBack(to: "General")
        goBack(to: "Settings")

        app.cells.staticTexts["About"].tap()
        for page in ["Open Source Components", "Special Thanks"] {
            app.cells.staticTexts[page].tap()
            app.navigationBars[page].waitToExist()
            goBack(to: "About")
        }
    }

    func testSavingTheGitSignatureReturnsToAdvanced() {
        app.tabBars.buttons["Settings"].tap()
        app.cells.staticTexts["Advanced"].tap()
        app.cells.staticTexts["Git Signature"].tap()
        let form = app.navigationBars["Git Signature"]
        form.waitToExist()
        let name = app.textFields.element(boundBy: 0)
        name.tap()
        name.typeText("Alice")
        let email = app.textFields.element(boundBy: 1)
        email.tap()
        email.typeText("alice@example.com")
        form.buttons["Save"].tap()

        XCTAssertTrue(form.waitForNonExistence(timeout: 5))
        app.staticTexts["Alice <alice@example.com>"].waitToExist()
    }

    func testKeyImportFormsOpen() {
        app.tabBars.buttons["Settings"].tap()
        app.cells.staticTexts["PGP Key"].tap()
        armorKeyAction().tap()
        app.navigationBars["PGP Key"].waitToExist()
        let scan = app.staticTexts["Scan Public Key QR codes"]
        for _ in 0 ..< 3 where !scan.isHittable {
            app.collectionViews.firstMatch.swipeUp()
        }
        scan.tap()
        app.navigationBars["Scan QR Code"].waitToExist()
        goBack(to: "PGP Key")
        goBack(to: "Settings")

        app.cells.staticTexts["Password Repository"].tap()
        app.navigationBars["Git Server"].waitToExist()
        app.buttons["sshKeyActions"].tap()
        armorKeyAction().tap()
        app.navigationBars["SSH Key"].waitToExist()
        goBack(to: "Git Server")
    }

    func testIncompleteKeyFormsStayOpen() {
        app.tabBars.buttons["Settings"].tap()
        app.cells.staticTexts["PGP Key"].tap()
        armorKeyAction().tap()
        let pgpForm = app.navigationBars["PGP Key"]
        pgpForm.waitToExist()
        pgpForm.buttons["Save"].tap()
        dismissCannotSaveAlert()
        XCTAssertTrue(pgpForm.exists)
        goBack(to: "Settings")

        app.cells.staticTexts["Password Repository"].tap()
        app.buttons["sshKeyActions"].tap()
        armorKeyAction().tap()
        let sshForm = app.navigationBars["SSH Key"]
        sshForm.waitToExist()
        sshForm.buttons["Done"].tap()
        dismissCannotSaveAlert()
        XCTAssertTrue(sshForm.exists)
    }

    func testSettingAPasscodeTurnsTheLockOn() {
        app.tabBars.buttons["Settings"].tap()
        let passcodeCell = app.cells.containing(.staticText, identifier: "Passcode Lock").firstMatch
        passcodeCell.staticTexts["Passcode Lock"].tap()
        let alert = app.alerts.firstMatch
        alert.waitToExist()
        let save = alert.buttons["Save"]
        XCTAssertFalse(save.isEnabled)

        alert.secureTextFields.element(boundBy: 0).tap()
        alert.secureTextFields.element(boundBy: 0).typeText("1234")
        alert.secureTextFields.element(boundBy: 1).tap()
        alert.secureTextFields.element(boundBy: 1).typeText("123")
        XCTAssertFalse(save.isEnabled)
        alert.secureTextFields.element(boundBy: 1).typeText("4")
        XCTAssertTrue(save.isEnabled)
        save.tap()

        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        passcodeCell.staticTexts["On"].waitToExist()
    }

    func testChangingThePasscodeAsksForTheCurrentOne() {
        app.tabBars.buttons["Settings"].tap()
        let passcodeRow = app.cells.staticTexts["Passcode Lock"]
        passcodeRow.tap()
        enterNewPasscode("1234")

        passcodeRow.tap()
        app.buttons["Change Passcode"].firstMatch.tap()
        let currentPasscode = app.secureTextFields["Enter passcode for Pass"]
        currentPasscode.waitToExist()
        XCTAssertFalse(app.alerts.firstMatch.exists)
        let start = currentPasscode.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -2))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 600)))
        XCTAssertTrue(currentPasscode.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 2))

        passcodeRow.tap()
        app.buttons["Change Passcode"].firstMatch.tap()
        currentPasscode.waitToExist()
        currentPasscode.tap()
        currentPasscode.typeText("1234")
        XCTAssertTrue(currentPasscode.waitForNonExistence(timeout: 5))
        enterNewPasscode("5678")

        passcodeRow.tap()
        app.buttons["Remove Passcode"].firstMatch.tap()
        currentPasscode.waitToExist()
        currentPasscode.tap()
        currentPasscode.typeText("5678")
        app.cells.containing(.staticText, identifier: "Passcode Lock").staticTexts["Off"].waitToExist()
    }

    func testThePasscodeLockFillsTheScreenAfterRotating() {
        app.tabBars.buttons["Settings"].tap()
        app.cells.staticTexts["Passcode Lock"].tap()
        enterNewPasscode("1234")
        XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.state == .runningBackgroundSuspended)
        app.activate()
        let passcode = app.secureTextFields["Enter passcode for Pass"]
        passcode.waitToExist()

        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            rotate(to: orientation)
            let screen = app.frame
            XCTAssertEqual(passcode.frame.midX, screen.midX, accuracy: 1)
            XCTAssertEqual(passcode.frame.midY, screen.midY - 20, accuracy: 1)
        }
    }

    private func rotate(to orientation: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = orientation
        let isTurned = expectation(for: NSPredicate { [app] _, _ in
            MainActor.assumeIsolated { (app!.frame.width > app!.frame.height) == orientation.isLandscape }
        }, evaluatedWith: nil)
        wait(for: [isTurned], timeout: 10)
    }

    private func enterNewPasscode(_ passcode: String) {
        let alert = app.alerts["Set Passcode"]
        alert.waitToExist()
        for index in 0 ... 1 {
            let field = alert.secureTextFields.element(boundBy: index)
            field.tap()
            field.typeText(passcode)
        }
        alert.buttons["Save"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
    }

    private func dismissCannotSaveAlert() {
        let alert = app.alerts["Cannot Save"]
        alert.waitToExist()
        alert.buttons.firstMatch.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
    }

    /// The current key source carries a check mark ("✓ ASCII-Armor Key").
    private func armorKeyAction() -> XCUIElement {
        app.sheets.buttons.matching(NSPredicate(format: "label ENDSWITH 'ASCII-Armor Key'")).firstMatch
    }

    private func goBack(to title: String) {
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        app.navigationBars[title].waitToExist()
    }

    /// List rows carry a sync marker and, after a comma, the folder or the number of entries ("↻ email, 1").
    private func entry(_ name: String) -> XCUIElement {
        app.collectionViews.buttons.matching(NSPredicate(format: "label ENDSWITH %@ OR label CONTAINS %@", " " + name, " " + name + ",")).firstMatch
    }

    private func hasInk(in image: CGImage, rect: CGRect) throws -> Bool {
        try inkFrame(in: XCTUnwrap(image.cropping(to: rect))) != nil
    }

    /// The bounds of the dark pixels, `nil` without any.
    private func inkFrame(in image: CGImage) throws -> CGRect? {
        let width = image.width, height = image.height
        var gray = [UInt8](repeating: 255, count: width * height)
        let context = try XCTUnwrap(
            CGContext(
                data: &gray,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            )
        )
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let ink = gray.indices.filter { gray[$0] < 128 }
        let columns = ink.map { $0 % width }, rows = ink.map { $0 / width }
        guard let left = columns.min(), let right = columns.max(), let top = rows.min(), let bottom = rows.max() else {
            return nil
        }
        return CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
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
