//
//  AlertPassphraseProviderTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassUI
import UIKit
import XCTest

@testable import Pass

@MainActor
final class AlertPassphraseProviderTest: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        try await super.tearDown()
    }

    /// The alert holds the typed passphrase in its text field; its OK action must not keep it alive.
    func testADismissedPromptIsReleased() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        self.window = window
        let provider = AlertPassphraseProvider(controller: host)
        _ = Task { await provider.passphrase(for: .pgpKey(keyID: ""), prefill: "secret") }
        let presented = expectation(for: NSPredicate { _, _ in host.presentedViewController is UIAlertController }, evaluatedWith: nil)
        await fulfillment(of: [presented], timeout: 5)

        weak let alert = host.presentedViewController
        host.dismiss(animated: false)

        let released = expectation(for: NSPredicate { _, _ in alert == nil }, evaluatedWith: nil)
        await fulfillment(of: [released], timeout: 5)
    }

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
