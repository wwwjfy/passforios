//
//  SecretsStoreTest.swift
//  PassStorageTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import XCTest

@testable import PassStorage

final class SecretsStoreTest: XCTestCase {
    private var keychain: InMemoryAppKeychain!
    private var secrets: SecretsStore!

    override func setUp() {
        super.setUp()
        keychain = InMemoryAppKeychain()
        secrets = SecretsStore(keyStore: keychain)
    }

    func testGitSecretsUseExistingKeychainKeys() {
        secrets.gitPassword = "password"
        secrets.gitSSHPrivateKeyPassphrase = "passphrase"

        XCTAssertEqual(keychain.get(for: "gitPassword"), "password")
        XCTAssertEqual(keychain.get(for: "gitSSHPrivateKeyPassphrase"), "passphrase")
        XCTAssertEqual(secrets.gitPassword, "password")
        XCTAssertEqual(secrets.gitSSHPrivateKeyPassphrase, "passphrase")
    }

    func testSettingNilRemovesSecret() {
        secrets.gitPassword = "password"

        secrets.gitPassword = nil

        XCTAssertFalse(keychain.contains(key: "gitPassword"))
    }

    func testRemoveGitSSHPrivateKeyKeepsOtherSecrets() {
        keychain.add(string: "ssh key", for: SSHKey.PRIVATE.getKeychainKey())
        keychain.add(string: "pgp key", for: PGPKey.PRIVATE.getKeychainKey())
        secrets.gitSSHPrivateKeyPassphrase = "passphrase"
        secrets.gitPassword = "password"

        secrets.removeGitSSHPrivateKey()

        XCTAssertFalse(keychain.contains(key: SSHKey.PRIVATE.getKeychainKey()))
        XCTAssertNil(secrets.gitSSHPrivateKeyPassphrase)
        XCTAssertEqual(secrets.gitPassword, "password")
        XCTAssertTrue(keychain.contains(key: PGPKey.PRIVATE.getKeychainKey()))
    }

    func testRemoveAll() {
        keychain.add(string: "pgp key", for: PGPKey.PRIVATE.getKeychainKey())
        secrets.gitPassword = "password"

        secrets.removeAll()

        XCTAssertFalse(keychain.contains(key: PGPKey.PRIVATE.getKeychainKey()))
        XCTAssertNil(secrets.gitPassword)
    }
}
