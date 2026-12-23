//
//  PasswordDecryptorTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassServices
import PassUI
import UIKit
import XCTest

@testable import Pass

@MainActor
final class PasswordDecryptorTest: XCTestCase {
    private var test: TestEnvironment!
    private var host: UIViewController!
    private var window: UIWindow?
    private var decrypted: [Password] = []
    private var failures = 0

    override func setUp() async throws {
        try await super.setUp()
        test = TestEnvironment(withRepository: true)
        try await test.environment.pgpAgent.importKeys(publicArmoredKey: PGP_RSA2048_PUBLIC_KEY, privateArmoredKey: PGP_RSA2048_PRIVATE_KEY)
        _ = try await test.environment.passwordStore.add(password: Password(name: "github", path: "github.gpg", plainText: "secret"))
        host = UIViewController()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        self.window = window
    }

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        test.removeRepository()
        test = nil
        try await super.tearDown()
    }

    private func decrypt(_ path: String, allowsUserInteraction: Bool) {
        decryptPassword(in: host, with: path, environment: test.environment, allowsUserInteraction: allowsUserInteraction) { [weak self] in
            self?.decrypted.append($0)
        } failure: { [weak self] in
            self?.failures += 1
        }
    }

    private func waitForFailure() async {
        let failed = expectation(for: NSPredicate { [weak self] _, _ in self?.failures == 1 }, evaluatedWith: nil)
        await fulfillment(of: [failed], timeout: 5)
    }

    func testANeededPassphraseFailsWithoutAPrompt() async {
        decrypt("github.gpg", allowsUserInteraction: false)

        await waitForFailure()
        XCTAssertTrue(decrypted.isEmpty)
        XCTAssertNil(host.presentedViewController)
    }

    func testAMissingFileFailsWithoutAnAlert() async {
        decrypt("gone.gpg", allowsUserInteraction: false)

        await waitForFailure()
        XCTAssertNil(host.presentedViewController)
    }

    func testYubiKeyFailsWithoutAnAlert() {
        test.settings.isYubiKeyEnabled = true

        decrypt("github.gpg", allowsUserInteraction: false)

        XCTAssertEqual(failures, 1)
        XCTAssertNil(host.presentedViewController)
    }

    func testWithUserInteractionTheErrorIsShownBeforeFailing() async {
        decrypt("gone.gpg", allowsUserInteraction: true)

        let shown = expectation(for: NSPredicate { [weak host] _, _ in host?.presentedViewController is UIAlertController }, evaluatedWith: nil)
        await fulfillment(of: [shown], timeout: 5)
        XCTAssertEqual(failures, 0)
    }

    func testThePopoverToSelectAKeyIsAnchoredInTheMiddle() {
        host.view.frame = CGRect(x: 0, y: 0, width: 800, height: 600)
        let popover = UIPopoverPresentationController(presentedViewController: UIViewController(), presenting: host)

        popover.anchorAtCenter(of: host.view)

        XCTAssertTrue(popover.sourceView === host.view)
        XCTAssertEqual(popover.sourceRect, CGRect(x: 400, y: 300, width: 0, height: 0))
        XCTAssertEqual(popover.permittedArrowDirections, [])
    }
}
