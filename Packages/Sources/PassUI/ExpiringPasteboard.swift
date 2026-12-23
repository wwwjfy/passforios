//
//  ExpiringPasteboard.swift
//  PassUI
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassServices
import UIKit
import UniformTypeIdentifiers

/// Lets the system expire the copied text, because an extension's process may end long before the expiration time.
public final class ExpiringPasteboard: Pasteboard {
    private let pasteboard: UIPasteboard

    public init(pasteboard: UIPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    public func copy(textToCopy: String?, expirationTime: Double) {
        let options: [UIPasteboard.OptionsKey: Any] = expirationTime > 0 ? [.expirationDate: Date(timeIntervalSinceNow: expirationTime)] : [:]
        pasteboard.setItems([[UTType.utf8PlainText.identifier: textToCopy ?? ""]], options: options)
    }
}
