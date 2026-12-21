//
//  GlobalsUI.swift
//  PassUI
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassStorage
import UIKit

public extension Globals {
    static let passwordDots = "••••••••••••"
    static let oneTimePasswordDots = "••••••"
    static let passwordFont = UIFont(name: "Courier-Bold", size: UIFont.labelFontSize - 1)

    static let otpNotification = bundleIdentifier + ".notification.otp"
    static let otpNotificationCategory = bundleIdentifier + ".notification.otp.category"
    static let otpNotificationCopyAction = bundleIdentifier + ".notification.otp.action.copy"

    static let tableCellButtonSize = CGFloat(20.0)
    static let passwordGeneratorLeftLayoutMargin = CGFloat(32)
}

public extension Bundle {
    var releaseVersionNumber: String? {
        infoDictionary?["CFBundleShortVersionString"] as? String
    }

    var buildVersionNumber: String? {
        infoDictionary?["CFBundleVersion"] as? String
    }
}
