//
//  EventBroadcaster.swift
//  PassServices
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation
import Synchronization

/// Delivers every event to all streams that exist when it is sent.
final class EventBroadcaster<Event: Sendable>: Sendable {
    private let continuations = Mutex<[UUID: AsyncStream<Event>.Continuation]>([:])

    deinit {
        finish()
    }

    /// Buffers from the moment of this call, so nothing is lost before the iteration starts.
    func stream() -> AsyncStream<Event> {
        let (stream, continuation) = AsyncStream.makeStream(of: Event.self)
        let id = UUID()
        continuation.onTermination = { [weak self] _ in
            self?.continuations.withLock { $0[id] = nil }
        }
        continuations.withLock { $0[id] = continuation }
        return stream
    }

    func send(_ event: Event) {
        for continuation in continuations.withLock({ Array($0.values) }) {
            continuation.yield(event)
        }
    }

    /// Ends the existing streams after their buffered events.
    func finish() {
        let finished = continuations.withLock { continuations in
            defer { continuations = [:] }
            return Array(continuations.values)
        }
        // outside the lock, because finishing calls `onTermination`
        for continuation in finished {
            continuation.finish()
        }
    }
}
