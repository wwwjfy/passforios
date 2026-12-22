//
//  GitTransportTest.swift
//  PassGitTests
//
//  Created by Mingshen Sun on 8/4/26.
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassStorage
import PassTestSupport
import XCTest
@testable import PassGit

/// Exercises the SSH and HTTPS transports against the servers started by scripts/git_servers.sh. The tests are skipped
/// when they are not running.
final class GitTransportTest: XCTestCase {
    private let keyStore = InMemoryAppKeychain()
    private let settings = InMemorySettings()
    private var workingDirectory: URL!

    override func setUp() {
        super.setUp()
        workingDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: workingDirectory)
        super.tearDown()
    }

    func testHTTPS() async throws {
        let credential = try httpsCredential(password: value("GIT_HTTPS_PASSWORD"))
        try await cloneCommitPushAndPull(from: url("GIT_HTTPS_URL"), credential: credential)
    }

    func testHTTPSAsksAgainAfterWrongPassword() async throws {
        let credential = try httpsCredential(password: "wrong")
        let password = try value("GIT_HTTPS_PASSWORD")
        settings.isRememberGitCredentialPassphraseOn = true
        let provider = TestPassphraseProvider { _ in password }

        _ = try await clone(from: url("GIT_HTTPS_URL"), credential: credential, passphraseProvider: provider)

        XCTAssertEqual(provider.requests.count, 1)
        XCTAssertEqual(keyStore.get(for: Globals.gitPassword), password)
    }

    func testHTTPSRejectedPasswordIsDeleted() async throws {
        let credential = try httpsCredential(password: "wrong")

        await assertCloneFails(from: try url("GIT_HTTPS_URL"), credential: credential) {
            XCTAssertEqual($0.localizedDescription, "GitAuthenticationFailed.".localize())
        }

        XCTAssertFalse(keyStore.contains(key: Globals.gitPassword))
    }

    func testHTTPSUntrustedCertificateIsRefused() async throws {
        let password = try value("GIT_HTTPS_PASSWORD")
        let credential = try httpsCredential(password: password)

        await assertCloneFails(from: try url("GIT_HTTPS_URL"), credential: credential, isCertificatePinned: false) {
            XCTAssertNotEqual($0.localizedDescription, "GitAuthenticationFailed.".localize())
        }

        XCTAssertEqual(keyStore.get(for: Globals.gitPassword), password)
    }

    func testSSH() async throws {
        let credential = try sshCredential(key: "GIT_SSH_PRIVATE_KEY_BASE64", passphrase: "")
        try await cloneCommitPushAndPull(from: url("GIT_SSH_URL"), credential: credential)
    }

    func testSSHWithUserNameFromSettings() async throws {
        let credential = try sshCredential(key: "GIT_SSH_PRIVATE_KEY_BASE64", passphrase: "")
        var components = try XCTUnwrap(URLComponents(url: url("GIT_SSH_URL"), resolvingAgainstBaseURL: false))
        components.user = nil

        _ = try await clone(from: XCTUnwrap(components.url), credential: credential)
    }

    func testSSHKeysWithPassphrase() async throws {
        for key in ["GIT_SSH_ENCRYPTED_KEY_BASE64", "GIT_SSH_ENCRYPTED_PEM_KEY_BASE64"] {
            let credential = try sshCredential(key: key, passphrase: value("GIT_SSH_KEY_PASSPHRASE"))
            _ = try await clone(from: url("GIT_SSH_URL"), credential: credential)
            try FileManager.default.removeItem(at: workingDirectory)
        }
    }

    func testSSHWrongPassphraseIsDeleted() async throws {
        for key in ["GIT_SSH_ENCRYPTED_KEY_BASE64", "GIT_SSH_ENCRYPTED_PEM_KEY_BASE64"] {
            let credential = try sshCredential(key: key, passphrase: "wrong")

            await assertCloneFails(from: try url("GIT_SSH_URL"), credential: credential) {
                XCTAssertTrue($0.isWrongSSHKeyPassphrase, "\(key): \($0)")
            }

            XCTAssertFalse(keyStore.contains(key: Globals.gitSSHPrivateKeyPassphrase))
        }
    }

    func testSSHUnknownKeyIsRejected() async throws {
        let credential = try sshCredential(key: "GIT_SSH_UNKNOWN_KEY_BASE64", passphrase: "")

        await assertCloneFails(from: try url("GIT_SSH_URL"), credential: credential) {
            XCTAssertEqual($0.localizedDescription, "GitAuthenticationFailed.".localize())
        }

        XCTAssertEqual(keyStore.get(for: Globals.gitSSHPrivateKeyPassphrase), "")
    }

    func testSSHUnreadableUnencryptedKeyKeepsPassphrase() async throws {
        let truncatedKeyData = try data("GIT_SSH_TRUNCATED_KEY_BASE64")
        let truncatedKey = try XCTUnwrap(String(bytes: truncatedKeyData, encoding: .utf8))
        let puttyKey = "PuTTY-User-Key-File-3: ssh-ed25519\nEncryption: none\nComment: key\nPublic-Lines: 2\nAAAAC3NzaC1lZDI1NTE5\nAAAA\n"
        for privateKey in [truncatedKey, puttyKey] {
            keyStore.add(string: privateKey, for: SSHKey.PRIVATE.getKeychainKey())
            keyStore.add(string: "passphrase", for: Globals.gitSSHPrivateKeyPassphrase)
            let credential = try GitCredential.from(authenticationMethod: .key, userName: value("GIT_SSH_USER"), keyStore: keyStore, settings: settings)

            await assertCloneFails(from: try url("GIT_SSH_URL"), credential: credential) {
                XCTAssertFalse($0.isWrongSSHKeyPassphrase, "\(privateKey.prefix(30)): \($0.localizedDescription)")
            }

            XCTAssertEqual(keyStore.get(for: Globals.gitSSHPrivateKeyPassphrase), "passphrase")
        }
    }

    // MARK: - Helpers

    private func cloneCommitPushAndPull(from url: URL, credential: GitCredential) async throws {
        let noQuestions = TestPassphraseProvider { _ in nil }
        let repository = try await clone(from: url, credential: credential)
        XCTAssertTrue(FileManager.default.fileExists(atPath: workingDirectory.appendingPathComponent("README").path))

        let fileName = UUID().uuidString
        try "content".write(to: workingDirectory.appendingPathComponent(fileName), atomically: true, encoding: .utf8)
        try repository.add(path: fileName)
        _ = try repository.commit(name: "Test", email: "test@example.com", message: "Add file")
        XCTAssertEqual(try repository.getLocalCommits().count, 1)
        let certificate = try certificate()
        try await credential.withCredentialOptions(passphraseProvider: noQuestions) { options in
            try repository.push(options: options.pinning(certificate)) { _, _ in }
        }
        XCTAssertEqual(try repository.getLocalCommits(), [])

        try await credential.withCredentialOptions(passphraseProvider: noQuestions) { options in
            try repository.pull(options: options.pinning(certificate), signature: GitSignature(name: "Test", email: "test@example.com")) { _, _ in }
        }
        XCTAssertEqual(noQuestions.requests, [])
    }

    private func clone(
        from url: URL,
        credential: GitCredential,
        passphraseProvider: TestPassphraseProvider = TestPassphraseProvider { _ in nil },
        isCertificatePinned: Bool = true
    ) async throws -> any GitRepository {
        let workingDirectory = workingDirectory!
        let certificate = try isCertificatePinned ? certificate() : nil
        return try await credential.withCredentialOptions(passphraseProvider: passphraseProvider) { options in
            try GitBackend.cloneRepository(
                from: url,
                to: workingDirectory,
                branchName: "master",
                options: options.pinning(certificate),
                transferProgressBlock: { _, _ in },
                checkoutProgressBlock: { _ in }
            )
        }
    }

    private func assertCloneFails(from url: URL, credential: GitCredential, isCertificatePinned: Bool = true, check: (Error) -> Void) async {
        do {
            _ = try await clone(from: url, credential: credential, isCertificatePinned: isCertificatePinned)
            XCTFail("Expected an error")
        } catch {
            check(error)
        }
    }

    private func httpsCredential(password: String) throws -> GitCredential {
        keyStore.add(string: password, for: Globals.gitPassword)
        return try GitCredential.from(authenticationMethod: .password, userName: value("GIT_HTTPS_USER"), keyStore: keyStore, settings: settings)
    }

    private func sshCredential(key: String, passphrase: String) throws -> GitCredential {
        let privateKey = try data(key)
        try keyStore.add(string: XCTUnwrap(String(bytes: privateKey, encoding: .utf8)), for: SSHKey.PRIVATE.getKeychainKey())
        keyStore.add(string: passphrase, for: Globals.gitSSHPrivateKeyPassphrase)
        return try GitCredential.from(authenticationMethod: .key, userName: value("GIT_SSH_USER"), keyStore: keyStore, settings: settings)
    }

    private func certificate() throws -> Data {
        try data("GIT_HTTPS_CERTIFICATE_BASE64")
    }

    /// Reads the value first, since XCTUnwrap turns a skip thrown inside it into a failure.
    private func data(_ name: String) throws -> Data {
        let value = try value(name)
        return try XCTUnwrap(Data(base64Encoded: value))
    }

    private func url(_ name: String) throws -> URL {
        let value = try value(name)
        return try XCTUnwrap(URL(string: value))
    }

    private func value(_ name: String) throws -> String {
        guard let value = ProcessInfo.processInfo.environment[name], !value.isEmpty else {
            throw XCTSkip("\(name) is not set, see scripts/git_servers.sh")
        }
        return value
    }
}

private extension GitCredentialOptions {
    func pinning(_ certificate: Data?) -> Self {
        var options = self
        options.pinnedCertificate = certificate
        return options
    }
}
