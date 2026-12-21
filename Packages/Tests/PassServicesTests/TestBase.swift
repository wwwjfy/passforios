//
//  TestBase.swift
//  PassServicesTests
//
//  Created by Danny Moesch on 08.12.18.
//  Copyright © 2018 Bob Sun. All rights reserved.
//

import XCTest

extension XCTestCase {
    /// Runs `body` in a task and waits for it while the run loop keeps serving the main queue, so that synchronous tests
    /// can call async code that hops to the main thread, e.g. the view context.
    func awaitResult<T>(timeout: TimeInterval = 10, _ body: @escaping () async throws -> T) throws -> T {
        var result: Result<T, Error>?
        let done = expectation(description: "async call finished")
        Task {
            do {
                result = .success(try await body())
            } catch {
                result = .failure(error)
            }
            done.fulfill()
        }
        wait(for: [done], timeout: timeout)
        return try XCTUnwrap(result).get()
    }
}
