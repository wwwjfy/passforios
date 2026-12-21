//
//  NotificationCenterDispatcher.swift
//  PassUI
//
//  Created by Danny Moesch on 29.09.21.
//  Copyright © 2021 Bob Sun. All rights reserved.
//

import PassCore
import PassStorage
import UIKit
import UserNotifications

public class NotificationCenterDispatcher: NSObject, UNUserNotificationCenterDelegate {
    public func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.actionIdentifier == Globals.otpNotificationCopyAction {
            if let otp = response.notification.request.content.userInfo["otp"] as? String {
                UIPasteboard.general.string = otp
            }
        }
        completionHandler()
    }

    public static func showOTPNotification(password: Password) {
        guard let otp = password.currentOtp else {
            return
        }
        let (name, namePath) = (password.name, password.namePath)
        UNUserNotificationCenter.current().getNotificationSettings { state in
            guard state.authorizationStatus == .authorized else {
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "OTPForPassword".localize(name)
            if Defaults.autoCopyOTP {
                content.body = "OTPHasBeenCopied".localize()
                UIPasteboard.general.string = otp
            } else {
                content.body = otp
                content.categoryIdentifier = Globals.otpNotificationCategory
                content.userInfo = [
                    "path": namePath,
                    "otp": otp,
                ]
            }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
            let request = UNNotificationRequest(identifier: Globals.otpNotification, content: content, trigger: trigger)
            UNUserNotificationCenter.current().add(request)
        }
    }
}
