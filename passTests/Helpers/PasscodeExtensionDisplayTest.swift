//
//  PasscodeExtensionDisplayTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import UIKit
import XCTest
@testable import PassUI

@MainActor
final class PasscodeExtensionDisplayTest: XCTestCase {
    private final class RecordingExtensionContext: NSExtensionContext {
        private(set) var cancellations = 0

        override func cancelRequest(withError _: Error) {
            cancellations += 1
        }
    }

    private let test = TestEnvironment()
    private let extensionContext = RecordingExtensionContext()
    private let parent = UIViewController()
    private let sender = UIViewController()
    private var window: UIWindow?
    private lazy var display = PasscodeExtensionDisplay(extensionContext: extensionContext, environment: test.environment)

    override func setUp() async throws {
        try await super.setUp()
        test.environment.passcodeLock.save(passcode: "1234")
        parent.addChild(sender)
        parent.view.addSubview(sender.view)
        sender.didMove(toParent: parent)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = parent
        window.makeKeyAndVisible()
        self.window = window
    }

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        try await super.tearDown()
    }

    func testWorkRunsOnceAfterTheUnlockedLockIsDismissed() async throws {
        var runs = 0
        display.presentPasscodeLock(sender) { [parent, sender] in
            runs += 1
            XCTAssertNil(parent.presentedViewController)
            XCTAssertNotNil(sender.view.window)
        }
        let lock = try await presentedLock()

        enter("1234", in: lock)
        XCTAssertEqual(runs, 0)
        lock.passcodeLockDidSucceed()

        await wait { runs > 0 }
        lock.passcodeLockDidSucceed()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(runs, 1)
        XCTAssertEqual(extensionContext.cancellations, 0)
    }

    func testCancellingNeverRunsTheWork() async throws {
        var runs = 0
        display.presentPasscodeLock(sender) { runs += 1 }
        let lock = try await presentedLock()

        enter("wrong", in: lock)
        lock.cancelButton?.sendActions(for: .touchUpInside)
        XCTAssertEqual(extensionContext.cancellations, 1)
        lock.passcodeLockDidCancel()

        await wait { self.parent.presentedViewController == nil }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(runs, 0)
    }

    func testTheCredentialListIsShownBeforeTheLockIsDismissed() async throws {
        var events: [String] = []
        display.presentPasscodeLockIfNeeded(sender) {
            events.append("before")
        } after: { [parent] in
            events.append("after")
            XCTAssertNotNil(parent.presentedViewController)
        }
        let lock = try await presentedLock()
        XCTAssertEqual(events, ["before"])

        enter("1234", in: lock)

        XCTAssertEqual(events, ["before", "after"])
    }

    private func enter(_ passcode: String, in lock: PasscodeLockViewController) {
        lock.passcodeTextField?.text = passcode
        lock.passcodeTextField?.sendActions(for: .editingChanged)
    }

    private func presentedLock() async throws -> PasscodeLockViewController {
        await wait { self.parent.presentedViewController?.viewIfLoaded?.window != nil && self.sender.view.window == nil }
        return try XCTUnwrap(parent.presentedViewController as? PasscodeLockViewController)
    }

    private func wait(until condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = Date(timeIntervalSinceNow: 5)
        while !condition() {
            guard Date() < deadline else {
                XCTFail("Timed out", file: file, line: line)
                return
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }
}
