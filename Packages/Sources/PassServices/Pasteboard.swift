//
//  Pasteboard.swift
//  PassServices
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation

/// Copies secrets to the general pasteboard and clears them again after `expirationTime` seconds.
@MainActor
public protocol Pasteboard: AnyObject, Sendable {
    func copy(textToCopy: String?, expirationTime: Double)
}

public extension Pasteboard {
    func copy(textToCopy: String?) {
        copy(textToCopy: textToCopy, expirationTime: 45)
    }
}

/// Stands in for the pasteboard in processes that never copy.
final class DiscardingPasteboard: Pasteboard {
    nonisolated init() {}

    func copy(textToCopy _: String?, expirationTime _: Double) {}
}
