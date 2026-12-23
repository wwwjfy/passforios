//
//  NotificationCenterDispatcher.swift
//  PassUI
//
//  Created by Danny Moesch on 29.09.21.
//  Copyright © 2021 Bob Sun. All rights reserved.
//

import PassCore
import PassServices
import PassStorage
import UIKit
import UserNotifications

public final class NotificationCenterDispatcher: NSObject, UNUserNotificationCenterDelegate {
    private let pasteboard: any Pasteboard

    public init(pasteboard: any Pasteboard) {
        self.pasteboard = pasteboard
    }

    public func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let otp = Self.otpToCopy(actionIdentifier: response.actionIdentifier, userInfo: response.notification.request.content.userInfo) else {
            return
        }
        await pasteboard.copy(textToCopy: otp)
    }

    public static func otpToCopy(actionIdentifier: String, userInfo: [AnyHashable: Any]) -> String? {
        guard actionIdentifier == Globals.otpNotificationCopyAction else {
            return nil
        }
        return userInfo["otp"] as? String
    }

    @MainActor
    public static func showOTPNotification(password: Password, settings: Settings, pasteboard: any Pasteboard) {
        guard let otp = password.currentOtp else {
            return
        }
        let (name, namePath) = (password.name, password.namePath)
        UNUserNotificationCenter.current().getNotificationSettings { state in
            guard state.authorizationStatus == .authorized else {
                return
            }
            Task { @MainActor in
                let content = notificationContent(name: name, namePath: namePath, otp: otp, settings: settings, pasteboard: pasteboard)
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
                let request = UNNotificationRequest(identifier: Globals.otpNotification, content: content, trigger: trigger)
                try? await UNUserNotificationCenter.current().add(request)
            }
        }
    }

    /// With auto-copy on, copies `otp` with the pasteboard's expiry; otherwise offers a copy action.
    @MainActor
    public static func notificationContent(name: String, namePath: String, otp: String, settings: Settings, pasteboard: any Pasteboard) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "OTPForPassword".localize(name)
        if settings.autoCopyOTP {
            content.body = "OTPHasBeenCopied".localize()
            pasteboard.copy(textToCopy: otp)
        } else {
            content.body = otp
            content.categoryIdentifier = Globals.otpNotificationCategory
            content.userInfo = [
                "path": namePath,
                "otp": otp,
            ]
        }
        return content
    }
}
