//
//  PasswordStoreEvent.swift
//  PassServices
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Combine

public enum PasswordStoreEvent: Sendable {
    /// The passwords changed. Entities fetched before may no longer exist.
    case updated
    /// The local commits were dropped. Follows `updated`.
    case localChangesDiscarded
    /// The local commits were sent to the remote.
    case pushed
    /// The store was erased. Follows `updated`.
    case erased
}

public extension PasswordStore {
    /// Calls `handler` for every event from now on, until the returned value is cancelled or released.
    @MainActor
    func observeEvents(_ handler: @escaping @MainActor (PasswordStoreEvent) -> Void) -> AnyCancellable {
        let events = events()
        let task = Task {
            for await event in events {
                handler(event)
            }
        }
        return AnyCancellable(task.cancel)
    }
}
