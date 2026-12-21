//
//  PersistenceController+UnitTestHelpers.swift
//  PassStorageTests
//
//  Created by Lysann Tranvouez on 2026-03-12.
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation
@testable import PassStorage

extension PersistenceController {
    static func forUnitTests() -> PersistenceController {
        PersistenceController(
            storeURL: URL(fileURLWithPath: "/dev/null"),
            repositoryURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        )
    }
}
