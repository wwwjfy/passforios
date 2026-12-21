//
//  GitCredentialTest.swift
//  PassGitTests
//
//  Created by Danny Moesch on 29.08.20.
//  Copyright © 2020 Bob Sun. All rights reserved.
//

import PassCore
import PassStorage
import PassTestSupport
import XCTest

@testable import PassGit

final class GitCredentialTest: XCTestCase {
    private let keyStore = InMemoryAppKeychain()
    private let settings = InMemorySettings()

    override func setUp() {
        super.setUp()

        keyStore.add(string: "password", for: Globals.gitPassword)
        keyStore.add(string: "passphrase", for: Globals.gitSSHPrivateKeyPassphrase)
    }

    func testDelete() {
        let password = GitCredential.from(authenticationMethod: .password, userName: "user", keyStore: keyStore, settings: settings)
        password.delete()
        XCTAssertFalse(keyStore.contains(key: Globals.gitPassword))
        XCTAssertTrue(keyStore.contains(key: Globals.gitSSHPrivateKeyPassphrase))

        let key = GitCredential.from(authenticationMethod: .key, userName: "user", keyStore: keyStore, settings: settings)
        key.delete()
        XCTAssertFalse(keyStore.contains(key: Globals.gitPassword))
        XCTAssertFalse(keyStore.contains(key: Globals.gitSSHPrivateKeyPassphrase))
    }

    func testOptions() {
        let password = GitCredential.from(authenticationMethod: .password, userName: "user", keyStore: keyStore, settings: settings)

        XCTAssertNotNil(password.getCredentialOptions().credentialProvider)
        XCTAssertNil(GitCredentialOptions().credentialProvider)
    }

    func testPasswordCredentialProvider() {
        let session = GitCredential.from(authenticationMethod: .password, userName: "user", keyStore: keyStore, settings: settings).makeSession()
        let credentialProvider = session.options.credentialProvider!

        XCTAssertEqual(credentialProvider.nextCredential(), .userPassPlaintext(userName: "user", password: "password"))
        XCTAssertNil(session.takePasswordRequest())
        (2 ..< 5).forEach { _ in
            XCTAssertNil(credentialProvider.nextCredential())
            XCTAssertEqual(session.takePasswordRequest(), GitCredentialSession.PasswordRequest(message: "FillInGitAccountPassword.".localize(), lastPassword: "password"))
            session.use(enteredPassword: "otherPassword")
            XCTAssertEqual(credentialProvider.nextCredential(), .userPassPlaintext(userName: "user", password: "otherPassword"))
        }
        XCTAssertNil(credentialProvider.nextCredential())
        XCTAssertNil(session.takePasswordRequest())
    }

    func testSSHKeyCredentialProvider() {
        keyStore.add(string: "privateKey", for: SSHKey.PRIVATE.getKeychainKey())
        let session = GitCredential.from(authenticationMethod: .key, userName: "user", keyStore: keyStore, settings: settings).makeSession()
        let credentialProvider = session.options.credentialProvider!

        XCTAssertEqual(
            credentialProvider.nextCredential(),
            .sshKeyMemory(userName: "user", publicKey: nil, privateKey: "privateKey", passphrase: "passphrase")
        )
        XCTAssertNil(credentialProvider.nextCredential())
        XCTAssertNil(session.takePasswordRequest())
    }

    func testRequestsPasswordWhenNoneIsStored() {
        keyStore.removeAllContent()
        let session = GitCredential.from(authenticationMethod: .key, userName: "user", keyStore: keyStore, settings: settings).makeSession()
        let credentialProvider = session.options.credentialProvider!

        XCTAssertNil(credentialProvider.nextCredential())
        XCTAssertEqual(session.takePasswordRequest(), GitCredentialSession.PasswordRequest(message: "FillInSshKeyPassphrase.".localize(), lastPassword: nil))
        XCTAssertNil(session.takePasswordRequest())
    }

    func testSaveToKeyStore() {
        settings.isRememberGitCredentialPassphraseOn = true
        keyStore.removeAllContent()
        let session = GitCredential.from(authenticationMethod: .key, userName: "user", keyStore: keyStore, settings: settings).makeSession()

        _ = session.options.credentialProvider!.nextCredential()
        session.use(enteredPassword: "otherPassword")
        _ = session.options.credentialProvider!.nextCredential()

        XCTAssertEqual(keyStore.get(for: Globals.gitSSHPrivateKeyPassphrase), "otherPassword")
    }

    func testDoNotSaveToKeyStoreWhenDisabled() {
        keyStore.removeAllContent()
        let session = GitCredential.from(authenticationMethod: .password, userName: "user", keyStore: keyStore, settings: settings).makeSession()

        _ = session.options.credentialProvider!.nextCredential()
        session.use(enteredPassword: "otherPassword")
        XCTAssertEqual(session.options.credentialProvider!.nextCredential(), .userPassPlaintext(userName: "user", password: "otherPassword"))

        XCTAssertNil(keyStore.get(for: Globals.gitPassword))
    }

    func testOperationRunsOffTheMainThreadWithStoredPassword() async throws {
        let credential = GitCredential.from(authenticationMethod: .password, userName: "user", keyStore: keyStore, settings: settings)
        let remote = FakeRemote(acceptedPassword: "password")
        let provider = TestPassphraseProvider { _ in nil }

        let result = try await credential.withCredentialOptions(passphraseProvider: provider, operation: remote.run)

        XCTAssertEqual(result, "authenticated")
        XCTAssertEqual(remote.runs, 1)
        XCTAssertFalse(remote.ranOnMainThread)
        XCTAssertEqual(provider.requests, [])
    }

    func testRejectedPasswordIsRequestedAndOperationRunsAgain() async throws {
        let credential = GitCredential.from(authenticationMethod: .password, userName: "user", keyStore: keyStore, settings: settings)
        let remote = FakeRemote(acceptedPassword: "otherPassword")
        let provider = TestPassphraseProvider { _ in "otherPassword" }

        let result = try await credential.withCredentialOptions(passphraseProvider: provider, operation: remote.run)

        XCTAssertEqual(result, "authenticated")
        XCTAssertEqual(remote.runs, 2)
        XCTAssertEqual(remote.triedPasswords, ["password", "otherPassword"])
        XCTAssertEqual(provider.requests, [TestPassphraseProvider.Request(request: .git(message: "FillInGitAccountPassword.".localize()), prefill: "password")])
    }

    func testCancelledRequestThrowsTheOperationError() async {
        let credential = GitCredential.from(authenticationMethod: .password, userName: "user", keyStore: keyStore, settings: settings)
        let remote = FakeRemote(acceptedPassword: "otherPassword")
        let provider = TestPassphraseProvider { _ in nil }

        do {
            _ = try await credential.withCredentialOptions(passphraseProvider: provider, operation: remote.run)
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? FakeRemote.AuthenticationError, FakeRemote.AuthenticationError())
        }
        XCTAssertEqual(remote.runs, 1)
        XCTAssertEqual(provider.requests.count, 1)
    }

    func testGivesUpAfterAllowedAttempts() async {
        let credential = GitCredential.from(authenticationMethod: .password, userName: "user", keyStore: keyStore, settings: settings)
        let remote = FakeRemote(acceptedPassword: "never entered")
        let provider = TestPassphraseProvider { _ in "otherPassword" }

        do {
            _ = try await credential.withCredentialOptions(passphraseProvider: provider, operation: remote.run)
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? FakeRemote.AuthenticationError, FakeRemote.AuthenticationError())
        }
        XCTAssertEqual(remote.triedPasswords, ["password", "otherPassword", "otherPassword", "otherPassword"])
        XCTAssertEqual(provider.requests.count, 3)
    }
}

/// Behaves like the git backend: asks for credentials until one is accepted and fails when it gets `nil`.
private final class FakeRemote {
    struct AuthenticationError: Error, Equatable {}

    private let acceptedPassword: String
    private let lock = NSLock()
    private var recordedRuns = 0
    private var recordedPasswords: [String] = []
    private var recordedMainThread = true

    init(acceptedPassword: String) {
        self.acceptedPassword = acceptedPassword
    }

    var runs: Int { lock.withLock { recordedRuns } }
    var triedPasswords: [String] { lock.withLock { recordedPasswords } }
    var ranOnMainThread: Bool { lock.withLock { recordedMainThread } }

    func run(options: GitCredentialOptions) throws -> String {
        lock.withLock {
            recordedRuns += 1
            recordedMainThread = Thread.isMainThread
        }
        while let credential = options.credentialProvider?.nextCredential() {
            guard case let .userPassPlaintext(_, password) = credential else {
                continue
            }
            lock.withLock { recordedPasswords.append(password) }
            if password == acceptedPassword {
                return "authenticated"
            }
        }
        throw AuthenticationError()
    }
}
