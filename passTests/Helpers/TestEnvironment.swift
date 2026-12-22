//
//  TestEnvironment.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation
import PassGit
import PassServices
import PassStorage

@testable import Pass

/// Services with in-memory settings and keychain and a repository in a temporary directory.
struct TestEnvironment {
    let settings = InMemorySettings()
    let keychain = InMemoryAppKeychain()
    let repositoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let pasteboard = RecordingPasteboard()
    let environment: AppEnvironment

    /// `withRepository` creates an empty git repository first, so the store can commit.
    init(withRepository: Bool = false) {
        if withRepository {
            try! GitBackend.initializeEmptyRepository(at: repositoryURL)
        }
        self.environment = AppEnvironment(
            settings: settings,
            keychain: keychain,
            persistence: PersistenceController(storeURL: URL(fileURLWithPath: "/dev/null"), repositoryURL: repositoryURL),
            pasteboard: pasteboard,
            repositoryURL: repositoryURL
        )
    }

    func removeRepository() {
        try? FileManager.default.removeItem(at: repositoryURL)
    }
}

final class RecordingPasteboard: Pasteboard {
    private(set) var copied: [String?] = []

    func copy(textToCopy: String?, expirationTime _: Double) {
        copied.append(textToCopy)
    }
}

/// Records what a screen shows in the progress overlay.
final class RecordingProgressPresenter: ProgressPresenting {
    enum Call: Equatable {
        case appearance(ProgressAppearance)
        case show(String)
        case progress(Float, String)
        case success(String)
        case error(String)
        case dismiss(TimeInterval, hasCompletion: Bool)
    }

    private(set) var calls: [Call] = []

    func setAppearance(_ appearance: ProgressAppearance) {
        calls.append(.appearance(appearance))
    }

    func show(status: String) {
        calls.append(.show(status))
    }

    func showProgress(_ progress: Float, status: String) {
        calls.append(.progress(progress, status))
    }

    func showSuccess(status: String) {
        calls.append(.success(status))
    }

    func showError(status: String) {
        calls.append(.error(status))
    }

    func dismiss(after delay: TimeInterval, completion: (() -> Void)?) {
        calls.append(.dismiss(delay, hasCompletion: completion != nil))
        completion?()
    }
}
