//
//  SecretsStore.swift
//  PassStorage
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation
import PassCore

/// Git credentials and other secrets kept in the keychain.
public final class SecretsStore: Sendable {
    private let keyStore: KeyStore

    public init(keyStore: KeyStore) {
        self.keyStore = keyStore
    }

    public var gitPassword: String? {
        get { keyStore.get(for: Globals.gitPassword) }
        set { try? keyStore.add(string: newValue, for: Globals.gitPassword) }
    }

    public var gitSSHPrivateKeyPassphrase: String? {
        get { keyStore.get(for: Globals.gitSSHPrivateKeyPassphrase) }
        set { try? keyStore.add(string: newValue, for: Globals.gitSSHPrivateKeyPassphrase) }
    }

    /// Removes the git SSH private key and its passphrase.
    public func removeGitSSHPrivateKey() {
        keyStore.removeContent(for: SSHKey.PRIVATE.getKeychainKey())
        gitSSHPrivateKeyPassphrase = nil
    }

    /// Removes every secret: PGP and SSH keys, passphrases and the git password.
    public func removeAll() {
        keyStore.removeAllContent()
    }
}
