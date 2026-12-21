//
//  SyncRepositoryIntentTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import AppIntents
import PassServices
import XCTest

@testable import Pass

final class SyncRepositoryIntentTest: XCTestCase {
    private static let localizations = ["de", "it"]

    func testKeepsTheIdentityOfTheSiriKitIntent() {
        XCTAssertEqual(SyncRepositoryIntent.persistentIdentifier, "SyncRepositoryIntent")
    }

    func testRunsInTheBackgroundOnAnUnlockedDevice() {
        XCTAssertEqual(SyncRepositoryIntent.supportedModes, .background)
        XCTAssertEqual(SyncRepositoryIntent.authenticationPolicy, .requiresAuthentication)
    }

    func testTextsAreTranslated() throws {
        let texts = UnattendedSyncError.allCases.map(\.localizedStringResource.key)
            + ["Sync Repository", "Sync the password repository.", "Sync repository with server", "Syncing was successful."]
        for localization in Self.localizations {
            let path = try XCTUnwrap(Bundle.main.path(forResource: localization, ofType: "lproj"))
            let bundle = try XCTUnwrap(Bundle(path: path))
            for text in texts {
                XCTAssertNotEqual(bundle.localizedString(forKey: text, value: "", table: nil), "", "\(localization): \(text)")
            }
        }
    }
}
