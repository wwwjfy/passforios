//
//  PassphraseProvider.swift
//  PassCore
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

public enum PassphraseRequest: Equatable, Sendable {
    /// The passphrase of the PGP private key with this ID; the ID is empty when the key is not known.
    case pgpKey(keyID: String)
    /// The git account password or SSH key passphrase, explained by `message`.
    case git(message: String)
}

/// Asks the user for a secret without blocking a thread while they answer.
public protocol PassphraseProvider: Sendable {
    /// Returns the entered secret, or `nil` if the user cancelled. `prefill` is the currently stored value, if any.
    func passphrase(for request: PassphraseRequest, prefill: String?) async -> String?
}
