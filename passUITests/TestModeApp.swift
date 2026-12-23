//
//  TestModeApp.swift
//  passUITests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import XCTest

/// Launches the app in UI test mode: an isolated, freshly seeded container with the RSA2048 test key and no network.
@MainActor
enum TestModeApp {
    static let passwords = [
        "github.gpg": "github-secret\nusername: octocat\nurl: https://github.com",
        "email/hotp.gpg": "hotp-secret\notpauth://hotp/test?secret=JBSWY3DPEHPK3PXP&counter=1",
        "email/work.gpg": "work-secret\nusername: alice@example.com\nurl: https://login.example.com/accounts/sign-in/continue?redirect=%2Fdashboard%2Fsettings%2Fsecurity",
    ]

    static func launch() throws -> XCUIApplication {
        let passwordsJSON = try JSONSerialization.data(withJSONObject: passwords)
        let app = XCUIApplication()
        app.launchArguments = ["--pass-ui-test-mode"]
        app.launchEnvironment = [
            "PASS_UITEST_PGP_PUBLIC_KEY": PGP_RSA2048_PUBLIC_KEY,
            "PASS_UITEST_PGP_PRIVATE_KEY": PGP_RSA2048_PRIVATE_KEY,
            "PASS_UITEST_PGP_PASSPHRASE": "passforios",
            "PASS_UITEST_PASSWORDS": try XCTUnwrap(String(bytes: passwordsJSON, encoding: .utf8)),
        ]
        app.launch()
        return app
    }
}

@MainActor
extension XCUIElement {
    func waitToExist(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(waitForExistence(timeout: 10), "\(self) does not exist", file: file, line: line)
    }
}
