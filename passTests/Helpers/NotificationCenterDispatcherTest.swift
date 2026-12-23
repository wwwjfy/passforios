//
//  NotificationCenterDispatcherTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassStorage
import PassUI
import XCTest

@testable import Pass

@MainActor
final class NotificationCenterDispatcherTest: XCTestCase {
    private let settings = InMemorySettings()
    private let pasteboard = RecordingPasteboard()

    func testAutoCopyUsesTheInjectedPasteboard() {
        settings.autoCopyOTP = true

        let content = NotificationCenterDispatcher.notificationContent(name: "github", namePath: "web/github", otp: "123456", settings: settings, pasteboard: pasteboard)

        XCTAssertEqual(pasteboard.copied, ["123456"])
        XCTAssertEqual(content.body, "OTPHasBeenCopied".localize())
        XCTAssertEqual(content.categoryIdentifier, "")
        XCTAssertTrue(content.userInfo.isEmpty)
    }

    func testWithoutAutoCopyTheCodeIsOfferedForCopying() {
        settings.autoCopyOTP = false

        let content = NotificationCenterDispatcher.notificationContent(name: "github", namePath: "web/github", otp: "123456", settings: settings, pasteboard: pasteboard)

        XCTAssertTrue(pasteboard.copied.isEmpty)
        XCTAssertEqual(content.body, "123456")
        XCTAssertEqual(content.categoryIdentifier, Globals.otpNotificationCategory)
        XCTAssertEqual(content.userInfo["otp"] as? String, "123456")
        XCTAssertEqual(content.userInfo["path"] as? String, "web/github")
    }

    func testOnlyTheCopyActionCopiesTheCode() {
        let userInfo: [AnyHashable: Any] = ["otp": "123456", "path": "web/github"]

        XCTAssertEqual(NotificationCenterDispatcher.otpToCopy(actionIdentifier: Globals.otpNotificationCopyAction, userInfo: userInfo), "123456")
        XCTAssertNil(NotificationCenterDispatcher.otpToCopy(actionIdentifier: UNNotificationDefaultActionIdentifier, userInfo: userInfo))
        XCTAssertNil(NotificationCenterDispatcher.otpToCopy(actionIdentifier: Globals.otpNotificationCopyAction, userInfo: [:]))
    }
}
