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

    func testRejectedPasswordIsDeletedWhenTheRequestIsCancelled() async {
        await assertFails(FakeRemote(acceptedPassword: "otherPassword"), answer: nil)
        XCTAssertFalse(keyStore.contains(key: Globals.gitPassword))
        XCTAssertTrue(keyStore.contains(key: Globals.gitSSHPrivateKeyPassphrase))
    }

    func testRejectedPasswordIsDeletedAfterAllowedAttempts() async {
        settings.isRememberGitCredentialPassphraseOn = true
        await assertFails(FakeRemote(acceptedPassword: "never entered"), answer: "otherPassword")
        XCTAssertFalse(keyStore.contains(key: Globals.gitPassword))
    }

    func testPasswordIsKeptWhenTheRemoteIsNotReached() async {
        let credential = GitCredential.from(authenticationMethod: .password, userName: "user", keyStore: keyStore, settings: settings)
        let provider = TestPassphraseProvider { _ in nil }
        do {
            try await credential.withCredentialOptions(passphraseProvider: provider) { _ in throw URLError(.notConnectedToInternet) }
            XCTFail("Expected an error")
        } catch {
            XCTAssertTrue(error is URLError)
        }
        XCTAssertEqual(keyStore.get(for: Globals.gitPassword), "password")
    }

    func testAcceptedPasswordIsKeptWhenTheOperationFails() async {
        await assertFails(FakeRemote(acceptedPassword: "password", errorAfterAuthentication: GitMergeConflictError(paths: ["file"])), answer: nil)
        XCTAssertEqual(keyStore.get(for: Globals.gitPassword), "password")
    }

    func testEnteredPasswordIsKeptWhenTheOperationFails() async {
        settings.isRememberGitCredentialPassphraseOn = true
        await assertFails(FakeRemote(acceptedPassword: "otherPassword", errorAfterAuthentication: GitMergeConflictError(paths: ["file"])), answer: "otherPassword")
        XCTAssertEqual(keyStore.get(for: Globals.gitPassword), "otherPassword")
    }

    func testKeyPassphraseIsKeptWhenTheServerRejectsTheKey() async {
        keyStore.add(string: "privateKey", for: SSHKey.PRIVATE.getKeychainKey())
        await assertFails(FakeRemote(acceptedPassword: "never entered"), answer: nil, authenticationMethod: .key)
        XCTAssertEqual(keyStore.get(for: Globals.gitSSHPrivateKeyPassphrase), "passphrase")
    }

    private func assertFails(_ remote: FakeRemote, answer: String?, authenticationMethod: GitAuthenticationMethod = .password) async {
        let credential = GitCredential.from(authenticationMethod: authenticationMethod, userName: "user", keyStore: keyStore, settings: settings)
        do {
            _ = try await credential.withCredentialOptions(passphraseProvider: TestPassphraseProvider { _ in answer }, operation: remote.run)
            XCTFail("Expected an error")
        } catch {}
    }
}

/// Behaves like the git backend: asks for credentials until one is accepted and fails when it gets `nil`.
private final class FakeRemote {
    struct AuthenticationError: Error, Equatable {}

    private let acceptedPassword: String
    private let errorAfterAuthentication: Error?
    private let lock = NSLock()
    private var recordedRuns = 0
    private var recordedPasswords: [String] = []
    private var recordedMainThread = true

    init(acceptedPassword: String, errorAfterAuthentication: Error? = nil) {
        self.acceptedPassword = acceptedPassword
        self.errorAfterAuthentication = errorAfterAuthentication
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
            let password =
                switch credential {
                case let .sshKeyMemory(_, _, _, password), let .userPassPlaintext(_, password):
                    password
                }
            lock.withLock { recordedPasswords.append(password) }
            if password == acceptedPassword {
                if let errorAfterAuthentication {
                    throw errorAfterAuthentication
                }
                return "authenticated"
            }
        }
        throw AuthenticationError()
    }
}
