//
//  GitCredential.swift
//  PassGit
//
//  Created by Mingshen Sun on 30/4/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import Foundation
import PassCore
import PassStorage
import Synchronization

public struct GitCredential: Sendable {
    private let credentialType: CredentialType
    private let keyStore: KeyStore
    private let settings: Settings

    enum CredentialType: Sendable {
        case http(userName: String)
        case ssh(userName: String, privateKey: String)

        var userName: String {
            switch self {
            case let .http(userName), let .ssh(userName, _):
                return userName
            }
        }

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

        /// Whether `error` shows that the stored password is wrong. For SSH the stored secret is the key passphrase, which
        /// the server rejecting the key says nothing about.
        func isPasswordRejected(by error: Error, isCredentialRejected: Bool) -> Bool {
            switch self {
            case .http:
                return isCredentialRejected
            case .ssh:
                return error.isWrongSSHKeyPassphrase
            }
        }

        /// Marks a failure to read an SSH key that is not encrypted, so that it is not taken for a wrong passphrase.
        func classify(_ error: Error) -> Error {
            guard case let .ssh(_, privateKey) = self, var gitError = error as? Libgit2Error, !SSHPrivateKey.isEncrypted(privateKey) else {
                return error
            }
            gitError.isPrivateKeyUnencrypted = true
            return gitError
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

    public static func from(authenticationMethod: GitAuthenticationMethod, userName: String, keyStore: KeyStore, settings: Settings) -> Self {
        switch authenticationMethod {
        case .password:
            return Self(credentialType: .http(userName: userName), keyStore: keyStore, settings: settings)
        case .key:
            let privateKey: String = keyStore.get(for: SSHKey.PRIVATE.getKeychainKey()) ?? ""
            return Self(credentialType: .ssh(userName: userName, privateKey: privateKey), keyStore: keyStore, settings: settings)
        }
    }

    /// Runs the remote `operation` with this credential. The backend asks for credentials synchronously, so when a password has to be entered, the operation is stopped, the user is asked through
    /// `passphraseProvider` and the operation runs again with the answer. If the user cancels, the error of the stopped
    /// operation is thrown. The stored password is deleted when the operation fails because of it.
    public nonisolated(nonsending) func withCredentialOptions<T>(
        passphraseProvider: PassphraseProvider,
        operation: (GitCredentialOptions) async throws -> T
    ) async throws -> T {
        let session = makeSession()
        while true {
            do {
                return try await operation(session.options)
            } catch {
                let error = credentialType.classify(error)
                let isRejected = credentialType.isPasswordRejected(by: error, isCredentialRejected: session.isCredentialRejected)
                guard let request = session.takePasswordRequest(),
                      let password = await passphraseProvider.passphrase(for: .git(message: request.message), prefill: request.lastPassword) else {
                    if isRejected {
                        delete()
                    }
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
        GitCredentialSession(credentialType: credentialType, keyStore: keyStore, settings: settings)
    }
}

/// Answers the backend's credential requests across the runs of one remote operation, never waiting for the user.
/// The stored password is used first. When a password has to be entered instead, the request is recorded and `nil`
/// returned, which fails the run; the entered password is then handed out in the next run.
final class GitCredentialSession: Sendable {
    struct PasswordRequest: Equatable {
        let message: String
        let lastPassword: String?
    }

    private struct State {
        var attempts = 1
        var passwordRequest: PasswordRequest?
        var enteredPassword: String?
        var isResultPending = false
        var isCredentialRejected = false
    }

    private let credentialType: GitCredential.CredentialType
    private let keyStore: KeyStore
    private let settings: Settings
    private let state = Mutex(State())

    init(credentialType: GitCredential.CredentialType, keyStore: KeyStore, settings: Settings) {
        self.credentialType = credentialType
        self.keyStore = keyStore
        self.settings = settings
    }

    var options: GitCredentialOptions {
        GitCredentialOptions(credentialProvider: GitCredentialProvider(userName: credentialType.userName) { [self] in nextCredential() })
    }

    /// Whether the remote did not accept the last credential, which it shows by asking for another one.
    var isCredentialRejected: Bool {
        state.withLock(\.isCredentialRejected)
    }

    func nextCredential() -> GitCredentialSpec? {
        state.withLock { state in
            if state.isResultPending {
                state.isResultPending = false
                state.isCredentialRejected = true
            }
            if state.attempts > credentialType.allowedAttempts {
                return nil
            }
            guard let password = nextPassword(&state) else {
                return nil
            }
            state.attempts += 1
            state.isResultPending = true
            state.isCredentialRejected = false
            return credentialType.createCredential(password: password)
        }
    }

    func takePasswordRequest() -> PasswordRequest? {
        state.withLock { state in
            defer { state.passwordRequest = nil }
            return state.passwordRequest
        }
    }

    func use(enteredPassword password: String) {
        state.withLock { state in
            state.enteredPassword = password
        }
    }

    private func nextPassword(_ state: inout State) -> String? {
        if let password = state.enteredPassword {
            state.enteredPassword = nil
            if settings.isRememberGitCredentialPassphraseOn {
                try? keyStore.add(string: password, for: credentialType.keyStoreKey)
            }
            return password
        }
        let lastPassword: String? = keyStore.get(for: credentialType.keyStoreKey)
        if lastPassword == nil || state.attempts != 1 {
            state.passwordRequest = PasswordRequest(message: credentialType.requestPassphraseMessage, lastPassword: lastPassword)
            return nil
        }
        return lastPassword
    }
}
