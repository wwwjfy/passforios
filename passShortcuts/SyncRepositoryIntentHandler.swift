//
//  SyncRepositoryIntentHandler.swift
//  passShortcuts
//
//  Created by Danny Moesch on 03.03.20.
//  Copyright © 2020 Bob Sun. All rights reserved.
//

import Intents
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

    public func handle(intent _: SyncRepositoryIntent, completion: @escaping (SyncRepositoryIntentResponse) -> Void) {
        guard Globals.startupError == nil else {
            completion(SyncRepositoryIntentResponse(code: .failure, userActivity: nil))
            return
        }
        Task {
            await completion(SyncRepositoryIntentResponse(code: syncRepository(), userActivity: nil))
        }
    }

    private func syncRepository() async -> SyncRepositoryIntentResponseCode {
        do {
            try await UnattendedSync(environment: environment).run()
            return .success
        } catch {
            switch error {
            case .unavailable:
                return .failure
            case .noRepository:
                return .noRepository
            case .noPassphrase:
                return .noPassphrase
            case .pullFailed:
                return .pullFailed
            case .pushFailed:
                return .pushFailed
            }
        }
    }
}
