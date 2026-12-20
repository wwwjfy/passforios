//
//  SecretsStore.swift
//  passKit
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation

/// Git credentials and other secrets kept in the keychain.
public final class SecretsStore {
    private let keyStore: KeyStore

    public init(keyStore: KeyStore = AppKeychain.shared) {
        self.keyStore = keyStore
    }

    public var gitPassword: String? {
        get { keyStore.get(for: Globals.gitPassword) }
        set { keyStore.add(string: newValue, for: Globals.gitPassword) }
    }

    public var gitSSHPrivateKeyPassphrase: String? {
        get { keyStore.get(for: Globals.gitSSHPrivateKeyPassphrase) }
        set { keyStore.add(string: newValue, for: Globals.gitSSHPrivateKeyPassphrase) }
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
