//
//  AlertPassphraseProviderTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassUI
import XCTest

@testable import Pass

final class AlertPassphraseProviderTest: XCTestCase {
    func testPGPKeyTitleShowsShortKeyID() {
        XCTAssertEqual(
            AlertPassphraseProvider.title(for: .pgpKey(keyID: "787EAE1A5FA3E749AA34CC6AA0645EBED862027E")),
            "Passphrase".localize() + " (D862027E)"
        )
    }

    func testPGPKeyTitleWithoutKeyID() {
        XCTAssertEqual(AlertPassphraseProvider.title(for: .pgpKey(keyID: "")), "Passphrase".localize())
    }

    func testPGPKeyMessage() {
        XCTAssertEqual(AlertPassphraseProvider.message(for: .pgpKey(keyID: "")), "FillInPgpPassphrase.".localize())
    }

    func testGitTitleAndMessage() {
        let request = PassphraseRequest.git(message: "FillInGitAccountPassword.".localize())

        XCTAssertEqual(AlertPassphraseProvider.title(for: request), "Password".localize())
        XCTAssertEqual(AlertPassphraseProvider.message(for: request), "FillInGitAccountPassword.".localize())
    }
}
