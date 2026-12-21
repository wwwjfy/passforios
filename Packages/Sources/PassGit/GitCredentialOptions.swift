//
//  GitCredentialOptions.swift
//  PassGit
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation

/// What to authenticate with, described independently of the git backend.
public enum GitCredentialSpec: Equatable, Sendable {
    case userPassPlaintext(userName: String, password: String)
    case sshKeyMemory(userName: String, publicKey: String?, privateKey: String, passphrase: String)
}

/// Answers the credential requests of one remote operation. The backend asks repeatedly until it is authenticated or
/// the provider returns `nil`, which is what makes retrying with a re-entered password possible.
public final class GitCredentialProvider: Sendable {
    /// For SSH remotes whose URL has no user name.
    let userName: String?
    private let provideCredential: @Sendable () -> GitCredentialSpec?

    public init(userName: String? = nil, provideCredential: @escaping @Sendable () -> GitCredentialSpec?) {
        self.userName = userName
        self.provideCredential = provideCredential
    }

    public func nextCredential() -> GitCredentialSpec? {
        provideCredential()
    }
}

/// Credentials handed to a remote operation.
public struct GitCredentialOptions: Sendable {
    public let credentialProvider: GitCredentialProvider?

    #if DEBUG
        /// A certificate to accept besides those the system trusts. Only the transport tests set it.
        var pinnedCertificate: Data?
    #endif

    /// Options without credentials, for remotes that do not require authentication.
    public init() {
        self.credentialProvider = nil
    }

    public init(credentialProvider: GitCredentialProvider) {
        self.credentialProvider = credentialProvider
    }
}
