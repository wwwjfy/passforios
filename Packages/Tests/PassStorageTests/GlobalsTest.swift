//
//  GlobalsTest.swift
//  PassStorageTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import CoreData
import XCTest

@testable import PassStorage

final class GlobalsTest: XCTestCase {
    /// Existing installs keep their keychain items, settings and files only while these stay the same.
    func testStoredDataIdentifiersAreUnchanged() {
        XCTAssertEqual(Globals.bundleIdentifier, "net.wwwjfy.passforios")
        XCTAssertEqual(Globals.groupIdentifier, "group.net.wwwjfy.passforios")
        XCTAssertEqual(Globals.gitPassword, "gitPassword")
        XCTAssertEqual(Globals.gitSSHPrivateKeyPassphrase, "gitSSHPrivateKeyPassphrase")
        XCTAssertEqual(Globals.pgpKeyPassphrase, "pgpKeyPassphrase")
        XCTAssertEqual(AppKeychain.getPGPKeyPassphraseKey(keyID: "ABCD"), "pgpKeyPassphrase-ABCD")
        XCTAssertEqual(PasscodeLock.identifier, "net.wwwjfy.passforiospasscode")
        XCTAssertEqual(PGPKey.PUBLIC.getKeychainKey(), "pgpPublicKey")
        XCTAssertEqual(PGPKey.PRIVATE.getKeychainKey(), "pgpPrivateKey")
        XCTAssertEqual(SSHKey.PRIVATE.getKeychainKey(), "sshPrivateKey")

        let container = Globals.sharedContainerURL.path
        XCTAssertEqual(Globals.repositoryURL.standardizedFileURL.path, container + "/Library/password-store")
        XCTAssertEqual(Globals.dbPath, container + "/Documents/pass.sqlite")
        XCTAssertEqual(Globals.pgpPublicKeyPath, container + "/Documents/gpg_key.pub")
        XCTAssertEqual(Globals.pgpPrivateKeyPath, container + "/Documents/gpg_key")
        XCTAssertEqual(Globals.gitSSHPrivateKeyPath, container + "/Documents/ssh_key")
    }

    func testResolveSharedContainerURLUsesAppGroupContainer() {
        let appGroupURL = URL(fileURLWithPath: "/tmp/app-group", isDirectory: true)

        XCTAssertEqual(Globals.resolveSharedContainerURL(appGroupURL), appGroupURL)
    }

    func testResolveSharedContainerURLFallsBackToTemporaryDirectory() {
        let url = Globals.resolveSharedContainerURL(nil)

        XCTAssertEqual(url.deletingLastPathComponent().standardizedFileURL, FileManager.default.temporaryDirectory.standardizedFileURL)
        XCTAssertEqual(url.lastPathComponent, Globals.groupIdentifier)
    }

    func testStartupError() {
        let model = NSManagedObjectModel()

        XCTAssertNil(Globals.startupError(isSharedContainerAvailable: true, model: model))
        XCTAssertEqual(Globals.startupError(isSharedContainerAvailable: false, model: model), .sharedContainerUnavailable)
        XCTAssertEqual(Globals.startupError(isSharedContainerAvailable: true, model: nil), .dataModelUnavailable)
        XCTAssertEqual(Globals.startupError(isSharedContainerAvailable: false, model: nil), .sharedContainerUnavailable)
    }
}
