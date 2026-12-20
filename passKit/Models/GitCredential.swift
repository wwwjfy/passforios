//
//  GitCredential.swift
//  passKit
//
//  Created by Mingshen Sun on 30/4/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import Foundation

/// What to authenticate with, described independently of the git backend.
public enum GitCredentialSpec: Equatable {
    case userPassPlaintext(userName: String, password: String)
    case sshKeyMemory(userName: String, publicKey: String?, privateKey: String, passphrase: String)
}

/// Answers the credential requests of one remote operation. The backend asks repeatedly until it is authenticated or
/// the provider returns `nil`, which is what makes retrying with a re-entered password possible.
public final class GitCredentialProvider {
    private let provideCredential: () -> GitCredentialSpec?

    init(provideCredential: @escaping () -> GitCredentialSpec?) {
        self.provideCredential = provideCredential
    }

    public func nextCredential() -> GitCredentialSpec? {
        provideCredential()
    }
}

/// Credentials handed to a remote operation.
public struct GitCredentialOptions {
    let credentialProvider: GitCredentialProvider?

    /// Options without credentials, for remotes that do not require authentication.
    public init() {
        self.credentialProvider = nil
    }

    init(credentialProvider: GitCredentialProvider) {
        self.credentialProvider = credentialProvider
    }
}

public struct GitCredential {
    private let credentialType: CredentialType
    private let keyStore: KeyStore

    enum CredentialType {
        case http(userName: String)
        case ssh(userName: String, privateKey: String)

        var requestPassphraseMessage: String {
            switch self {
            case .http:
                return "FillInGitAccountPassword.".localize()
            case .ssh:
                return "FillInSshKeyPassphrase.".localize()
            }
        }

        var keyStoreKey: String {
            switch self {
            case .http:
                return Globals.gitPassword
            case .ssh:
                return Globals.gitSSHPrivateKeyPassphrase
            }
        }

        var allowedAttempts: Int {
            switch self {
            case .http:
                return 4
            case .ssh:
                return 1
            }
        }

        func createCredential(password: String) -> GitCredentialSpec {
            switch self {
            case let .http(userName):
                return .userPassPlaintext(userName: userName, password: password)
            case let .ssh(userName, privateKey):
                return .sshKeyMemory(userName: userName, publicKey: nil, privateKey: privateKey, passphrase: password)
            }
        }
    }

    public static func from(authenticationMethod: GitAuthenticationMethod, userName: String, keyStore: KeyStore) -> Self {
        switch authenticationMethod {
        case .password:
            return Self(credentialType: .http(userName: userName), keyStore: keyStore)
        case .key:
            let privateKey: String = keyStore.get(for: SSHKey.PRIVATE.getKeychainKey()) ?? ""
            return Self(credentialType: .ssh(userName: userName, privateKey: privateKey), keyStore: keyStore)
        }
    }

    /// Runs the remote `operation` on a background queue with this credential. The backend asks for credentials
    /// synchronously, so when a password has to be entered, the operation is stopped, the user is asked through
    /// `passphraseProvider` and the operation runs again with the answer. If the user cancels, the error of the stopped
    /// operation is thrown.
    public func withCredentialOptions<T>(
        passphraseProvider: PassphraseProvider,
        operation: @escaping (GitCredentialOptions) throws -> T
    ) async throws -> T {
        let session = makeSession()
        while true {
            do {
                return try await Self.runInBackground { try operation(session.options) }
            } catch {
                guard let request = session.takePasswordRequest(),
                      let password = await passphraseProvider.passphrase(for: .git(message: request.message), prefill: request.lastPassword) else {
                    throw error
                }
                session.use(enteredPassword: password)
            }
        }
    }

    /// Options that only use the stored password and never ask for one, for callers without a user interface.
    public func getCredentialOptions() -> GitCredentialOptions {
        makeSession().options
    }

    public func delete() {
        keyStore.removeContent(for: credentialType.keyStoreKey)
    }

    func makeSession() -> GitCredentialSession {
        GitCredentialSession(credentialType: credentialType, keyStore: keyStore)
    }

    private static func runInBackground<T>(_ body: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try body() })
            }
        }
    }
}

/// Answers the backend's credential requests across the runs of one remote operation, never waiting for the user.
/// The stored password is used first. When a password has to be entered instead, the request is recorded and `nil`
/// returned, which fails the run; the entered password is then handed out in the next run.
final class GitCredentialSession {
    struct PasswordRequest: Equatable {
        let message: String
        let lastPassword: String?
    }

    private let credentialType: GitCredential.CredentialType
    private let keyStore: KeyStore
    private let lock = NSLock()
    private var attempts = 1
    private var passwordRequest: PasswordRequest?
    private var enteredPassword: String?

    init(credentialType: GitCredential.CredentialType, keyStore: KeyStore) {
        self.credentialType = credentialType
        self.keyStore = keyStore
    }

    var options: GitCredentialOptions {
        GitCredentialOptions(credentialProvider: GitCredentialProvider { [self] in nextCredential() })
    }

    func nextCredential() -> GitCredentialSpec? {
        lock.withLock {
            if attempts > credentialType.allowedAttempts {
                return nil
            }
            guard let password = passwordLocked() else {
                return nil
            }
            attempts += 1
            return credentialType.createCredential(password: password)
        }
    }

    func takePasswordRequest() -> PasswordRequest? {
        lock.withLock {
            defer { passwordRequest = nil }
            return passwordRequest
        }
    }

    func use(enteredPassword password: String) {
        lock.withLock {
            enteredPassword = password
        }
    }

    private func passwordLocked() -> String? {
        if let password = enteredPassword {
            enteredPassword = nil
            if Defaults.isRememberGitCredentialPassphraseOn {
                keyStore.add(string: password, for: credentialType.keyStoreKey)
            }
            return password
        }
        let lastPassword: String? = keyStore.get(for: credentialType.keyStoreKey)
        if lastPassword == nil || attempts != 1 {
            passwordRequest = PasswordRequest(message: credentialType.requestPassphraseMessage, lastPassword: lastPassword)
            return nil
        }
        return lastPassword
    }
}
