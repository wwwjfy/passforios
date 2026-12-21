//
//  TestBase.swift
//  PassServicesTests
//
//  Created by Danny Moesch on 08.12.18.
//  Copyright © 2018 Bob Sun. All rights reserved.
//

import XCTest

extension XCTestCase {
    /// Async variant of `XCTAssertThrowsError`.
    func assertThrowsError(_ body: () async throws -> some Any, check: (Error) -> Void, file: StaticString = #filePath, line: UInt = #line) async {
        do {
            _ = try await body()
            XCTFail("Expected an error", file: file, line: line)
        } catch {
            check(error)
        }
    }
}
