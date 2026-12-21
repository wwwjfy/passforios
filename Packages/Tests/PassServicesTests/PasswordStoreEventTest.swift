//
//  PasswordStoreEventTest.swift
//  PassServicesTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Combine
import PassStorage
import XCTest

@testable import PassServices

@MainActor
final class PasswordStoreEventTest: XCTestCase {
    private var environment: AppEnvironment!

    override func setUp() async throws {
        try await super.setUp()
        environment = AppEnvironment(
            settings: InMemorySettings(),
            keychain: InMemoryAppKeychain(),
            persistence: .forUnitTests(),
            pasteboard: TestPasteboard(),
            repositoryURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        )
    }

    override func tearDown() async throws {
        environment = nil
        try await super.tearDown()
    }

    func testEveryStreamGetsTheEventsSentAfterItsCreation() async {
        let broadcaster = EventBroadcaster<Int>()
        let first = broadcaster.stream()
        broadcaster.send(1)
        let second = broadcaster.stream()
        broadcaster.send(2)
        broadcaster.finish()

        let firstEvents = await first.reduce(into: []) { @Sendable in $0.append($1) }
        let secondEvents = await second.reduce(into: []) { @Sendable in $0.append($1) }
        XCTAssertEqual(firstEvents, [1, 2])
        XCTAssertEqual(secondEvents, [2])
    }

    func testStreamsEndWithTheBroadcaster() async {
        var broadcaster: EventBroadcaster<Int>? = EventBroadcaster()
        let stream = broadcaster!.stream()
        broadcaster = nil

        let events = await stream.reduce(into: []) { @Sendable in $0.append($1) }
        XCTAssertEqual(events, [])
    }

    func testObserverGetsEventsUntilItIsReleased() async {
        let store = environment.passwordStore
        let erased = expectation(description: "erased")
        var received: [PasswordStoreEvent] = []
        var observation: AnyCancellable? = store.observeEvents { event in
            received.append(event)
            if event == .erased {
                erased.fulfill()
            }
        }
        XCTAssertNotNil(observation)

        await store.eraseStoreData()
        await fulfillment(of: [erased], timeout: 5)
        observation = nil

        let nextErased = expectation(description: "erased again")
        let nextObservation = store.observeEvents { event in
            if event == .erased {
                nextErased.fulfill()
            }
        }
        await store.eraseStoreData()
        await fulfillment(of: [nextErased], timeout: 5)
        nextObservation.cancel()

        XCTAssertEqual(received, [.updated, .erased])
    }
}
