//
//  UnattendedSync.swift
//  PassServices
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation
import PassGit
import PassStorage

public enum UnattendedSyncError: Error, Equatable, CaseIterable {
    case unavailable
    case noRepository
    case noPassphrase
    case pullFailed
    case pushFailed
}

/// Pulls and then pushes local commits without a user interface: only stored git credentials are used, and they are kept
/// when the remote rejects them.
public struct UnattendedSync: Sendable {
    private let environment: AppEnvironment

    public init(environment: AppEnvironment) {
        self.environment = environment
    }

    public func run() async throws(UnattendedSyncError) {
        let passwordStore = environment.passwordStore
        guard passwordStore.repositoryExists() else {
            throw .noRepository
        }
        guard isPassphraseStored else {
            throw .noPassphrase
        }
        do {
            try await passwordStore.pullRepository(options: gitCredential.getCredentialOptions())
        } catch {
            throw .pullFailed
        }
        if await passwordStore.numberOfLocalCommits > 0 {
            do {
                try await passwordStore.pushRepository(options: gitCredential.getCredentialOptions())
            } catch {
                throw .pushFailed
            }
        }
    }

    private var gitCredential: GitCredential {
        GitCredential.from(
            authenticationMethod: environment.settings.gitAuthenticationMethod,
            userName: environment.settings.gitUsername,
            keyStore: environment.keychain,
            settings: environment.settings
        )
    }

    private var isPassphraseStored: Bool {
        switch environment.settings.gitAuthenticationMethod {
        case .password:
            environment.keychain.contains(key: Globals.gitPassword)
        case .key:
            environment.keychain.contains(key: Globals.gitSSHPrivateKeyPassphrase)
        }
    }
}
