//
//  TestEnvironment.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation
import PassServices
import PassStorage

/// Services with in-memory settings and keychain and a repository in a temporary directory.
struct TestEnvironment {
    let settings = InMemorySettings()
    let keychain = InMemoryAppKeychain()
    let repositoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let environment: AppEnvironment

    init() {
        self.environment = AppEnvironment(
            settings: settings,
            keychain: keychain,
            persistence: PersistenceController(storeURL: URL(fileURLWithPath: "/dev/null"), repositoryURL: repositoryURL),
            pasteboard: NoPasteboard(),
            repositoryURL: repositoryURL
        )
    }

    func removeRepository() {
        try? FileManager.default.removeItem(at: repositoryURL)
    }
}

private final class NoPasteboard: Pasteboard {
    func copy(textToCopy _: String?, expirationTime _: Double) {}
}
