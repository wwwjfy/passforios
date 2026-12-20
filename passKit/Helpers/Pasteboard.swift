//
//  Pasteboard.swift
//  passKit
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import UIKit

/// Copies secrets to the general pasteboard and clears them again after `expirationTime` seconds.
public protocol Pasteboard: AnyObject {
    func copy(textToCopy: String?, expirationTime: Double)
}

public extension Pasteboard {
    func copy(textToCopy: String?) {
        copy(textToCopy: textToCopy, expirationTime: 45)
    }
}

/// Clears the pasteboard only while the process keeps running; the app uses a pasteboard that asks for background time.
public final class ExpiringPasteboard: Pasteboard {
    public init() {}

    public func copy(textToCopy: String?, expirationTime: Double) {
        UIPasteboard.general.string = textToCopy ?? ""
        guard expirationTime > 0 else {
            return
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + expirationTime) {
            UIPasteboard.general.string = ""
        }
    }
}
