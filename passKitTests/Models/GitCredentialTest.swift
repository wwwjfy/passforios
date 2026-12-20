//
//  GitCredentialTest.swift
//  passKitTests
//
//  Created by Danny Moesch on 29.08.20.
//  Copyright © 2020 Bob Sun. All rights reserved.
//

import XCTest

@testable import passKit

final class GitCredentialTest: XCTestCase {
    private let keyStore = DictBasedKeychain()
    private var originalSettings: Settings!

    override func setUp() {
        super.setUp()

        keyStore.add(string: "password", for: Globals.gitPassword)
        keyStore.add(string: "passphrase", for: Globals.gitSSHPrivateKeyPassphrase)

        originalSettings = passKit.Defaults
        passKit.Defaults = InMemorySettings()
    }

    override func tearDown() {
        passKit.Defaults = originalSettings

        super.tearDown()
    }

    func testDelete() {
        let password = GitCredential.from(authenticationMethod: .password, userName: "user", keyStore: keyStore)
        password.delete()
        XCTAssertFalse(keyStore.contains(key: Globals.gitPassword))
        XCTAssertTrue(keyStore.contains(key: Globals.gitSSHPrivateKeyPassphrase))

        let key = GitCredential.from(authenticationMethod: .key, userName: "user", keyStore: keyStore)
        key.delete()
        XCTAssertFalse(keyStore.contains(key: Globals.gitPassword))
        XCTAssertFalse(keyStore.contains(key: Globals.gitSSHPrivateKeyPassphrase))
    }

    func testOptions() {
        let password = GitCredential.from(authenticationMethod: .password, userName: "user", keyStore: keyStore)

        XCTAssertNotNil(password.getCredentialOptions().credentialProvider)
        XCTAssertNil(GitCredentialOptions().credentialProvider)
    }

    func testPasswordCredentialProvider() {
        let password = GitCredential.from(authenticationMethod: .password, userName: "user", keyStore: keyStore)
        let expectation = expectation(description: "Password is requested.")
        expectation.assertForOverFulfill = true
        expectation.expectedFulfillmentCount = 3
        let options = password.getCredentialOptions { _, _ in
            expectation.fulfill()
            return "otherPassword"
        }
        let credentialProvider = options.credentialProvider!

        XCTAssertEqual(credentialProvider.nextCredential(), .userPassPlaintext(userName: "user", password: "password"))
        (2 ..< 5).forEach { _ in
            XCTAssertEqual(credentialProvider.nextCredential(), .userPassPlaintext(userName: "user", password: "otherPassword"))
        }
        XCTAssertNil(credentialProvider.nextCredential())
        wait(for: [expectation], timeout: 0)
    }

    func testSSHKeyCredentialProvider() {
        keyStore.add(string: "privateKey", for: SSHKey.PRIVATE.getKeychainKey())
        let credentialProvider = getCredentialProvider(authenticationMethod: .key)

        XCTAssertEqual(
            credentialProvider.nextCredential(),
            .sshKeyMemory(userName: "user", publicKey: nil, privateKey: "privateKey", passphrase: "passphrase")
        )
        XCTAssertNil(credentialProvider.nextCredential())
    }

    func testCannotGetPassword() {
        let credentialProvider = getCredentialProvider(authenticationMethod: .password)

        XCTAssertNotNil(credentialProvider.nextCredential())
        XCTAssertNil(credentialProvider.nextCredential())
    }

    func testSaveToKeyStore() {
        let credentialProvider = getCredentialProvider(authenticationMethod: .key, password: "otherPassword")

        passKit.Defaults.isRememberGitCredentialPassphraseOn = true
        keyStore.removeAllContent()
        _ = credentialProvider.nextCredential()

        XCTAssertEqual(keyStore.get(for: Globals.gitSSHPrivateKeyPassphrase), "otherPassword")
    }

    private func getCredentialProvider(authenticationMethod: GitAuthenticationMethod, password: String? = nil) -> GitCredentialProvider {
        let credential = GitCredential.from(authenticationMethod: authenticationMethod, userName: "user", keyStore: keyStore)
        return credential.getCredentialOptions { _, _ in password }.credentialProvider!
    }
}
