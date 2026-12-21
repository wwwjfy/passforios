//
//  SyncRepositoryIntentHandler.swift
//  passShortcuts
//
//  Created by Danny Moesch on 03.03.20.
//  Copyright © 2020 Bob Sun. All rights reserved.
//

import Intents
import PassGit
import PassServices
import PassStorage

public class SyncRepositoryIntentHandler: NSObject, SyncRepositoryIntentHandling {
    private let makeEnvironment: () -> AppEnvironment
    private lazy var environment = makeEnvironment()

    /// `makeEnvironment` is called only when there is no startup error.
    init(environment makeEnvironment: @escaping () -> AppEnvironment) {
        self.makeEnvironment = makeEnvironment
        super.init()
    }

    private var passwordStore: PasswordStore {
        environment.passwordStore
    }

    private var keychain: KeyStore {
        environment.keychain
    }

    private var gitCredential: GitCredential {
        GitCredential.from(
            authenticationMethod: environment.settings.gitAuthenticationMethod,
            userName: environment.settings.gitUsername,
            keyStore: keychain,
            settings: environment.settings
        )
    }

    public func handle(intent _: SyncRepositoryIntent, completion: @escaping (SyncRepositoryIntentResponse) -> Void) {
        guard Globals.startupError == nil else {
            completion(SyncRepositoryIntentResponse(code: .failure, userActivity: nil))
            return
        }
        guard passwordStore.repositoryExists() else {
            completion(SyncRepositoryIntentResponse(code: .noRepository, userActivity: nil))
            return
        }
        guard isPasswordRemembered else {
            completion(SyncRepositoryIntentResponse(code: .noPassphrase, userActivity: nil))
            return
        }
        Task {
            await completion(SyncRepositoryIntentResponse(code: syncRepository(), userActivity: nil))
        }
    }

    private func syncRepository() async -> SyncRepositoryIntentResponseCode {
        do {
            try await passwordStore.pullRepository(options: gitCredential.getCredentialOptions())
        } catch {
            return .pullFailed
        }
        if await passwordStore.numberOfLocalCommits > 0 {
            do {
                try await passwordStore.pushRepository(options: gitCredential.getCredentialOptions())
            } catch {
                return .pushFailed
            }
        }
        return .success
    }

    private var isPasswordRemembered: Bool {
        let authenticationMethod = environment.settings.gitAuthenticationMethod
        return authenticationMethod == .password && keychain.contains(key: Globals.gitPassword)
            || authenticationMethod == .key && keychain.contains(key: Globals.gitSSHPrivateKeyPassphrase)
    }
}
