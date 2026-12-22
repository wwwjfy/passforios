//
//  SSHPrivateKeyTest.swift
//  PassGitTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Libgit2
import PassCore
import PassStorage
import PassTestSupport
import XCTest

@testable import PassGit

final class SSHPrivateKeyTest: XCTestCase {
    private let keyStore = InMemoryAppKeychain()
    private let settings = InMemorySettings()

    func testOpenSSHKeys() {
        XCTAssertFalse(SSHPrivateKey.isEncrypted(openSSHKey(cipher: "none")))
        XCTAssertTrue(SSHPrivateKey.isEncrypted(openSSHKey(cipher: "aes256-ctr")))
        XCTAssertTrue(SSHPrivateKey.isEncrypted(openSSHKey(cipher: "aes256-gcm@openssh.com")))
    }

    func testOpenSSHKeysCutShort() {
        XCTAssertFalse(SSHPrivateKey.isEncrypted(openSSHKey(cipher: "none", lines: 1)))
        XCTAssertTrue(SSHPrivateKey.isEncrypted(openSSHKey(cipher: "aes256-ctr", lines: 1)))
        XCTAssertFalse(SSHPrivateKey.isEncrypted("-----BEGIN OPENSSH PRIVATE KEY-----\nb3Bl\n-----END OPENSSH PRIVATE KEY-----\n"))
    }

    func testPEMKeys() {
        let encrypted = "-----BEGIN RSA PRIVATE KEY-----\nProc-Type: 4,ENCRYPTED\nDEK-Info: AES-128-CBC,00\n\nAAAA\n-----END RSA PRIVATE KEY-----\n"
        XCTAssertTrue(SSHPrivateKey.isEncrypted(encrypted))
        XCTAssertTrue(SSHPrivateKey.isEncrypted("-----BEGIN ENCRYPTED PRIVATE KEY-----\nAAAA\n-----END ENCRYPTED PRIVATE KEY-----\n"))
        XCTAssertFalse(SSHPrivateKey.isEncrypted("-----BEGIN RSA PRIVATE KEY-----\nAAAA\n-----END RSA PRIVATE KEY-----\n"))
        XCTAssertFalse(SSHPrivateKey.isEncrypted("-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----\n"))
    }

    func testOtherFormatsAreNotEncrypted() {
        XCTAssertFalse(SSHPrivateKey.isEncrypted("PuTTY-User-Key-File-3: ssh-ed25519\nEncryption: aes256-cbc\n"))
        XCTAssertFalse(SSHPrivateKey.isEncrypted("not a key"))
        XCTAssertFalse(SSHPrivateKey.isEncrypted(""))
    }

    func testUnreadableEncryptedKeyIsAWrongPassphrase() async {
        let error = await failingClone(privateKey: openSSHKey(cipher: "aes256-ctr"))
        XCTAssertTrue(error.isWrongSSHKeyPassphrase)
        XCTAssertFalse(keyStore.contains(key: Globals.gitSSHPrivateKeyPassphrase))
    }

    func testUnreadableUnencryptedKeyIsNotAWrongPassphrase() async {
        let error = await failingClone(privateKey: openSSHKey(cipher: "none"))
        XCTAssertFalse(error.isWrongSSHKeyPassphrase)
        XCTAssertEqual(error.localizedDescription, Self.unreadableKeyMessage)
        XCTAssertEqual(keyStore.get(for: Globals.gitSSHPrivateKeyPassphrase), "passphrase")
    }

    private static let unreadableKeyMessage =
        "failed to authenticate SSH session: Unable to extract public key from private key file: Unsupported private key file format"

    private func failingClone(privateKey: String) async -> Error {
        keyStore.add(string: privateKey, for: SSHKey.PRIVATE.getKeychainKey())
        keyStore.add(string: "passphrase", for: Globals.gitSSHPrivateKeyPassphrase)
        let credential = GitCredential.from(authenticationMethod: .key, userName: "user", keyStore: keyStore, settings: settings)
        do {
            try await credential.withCredentialOptions(passphraseProvider: TestPassphraseProvider { _ in nil }) { options in
                _ = options.credentialProvider?.nextCredential()
                throw Libgit2Error(code: -1, category: Int32(GIT_ERROR_SSH.rawValue), message: Self.unreadableKeyMessage)
            }
            XCTFail("Expected an error")
        } catch {
            return error
        }
        return AppError.gitCommit
    }

    /// An OpenSSH private key whose body starts like a real one, wrapped at 70 characters as ssh-keygen does.
    private func openSSHKey(cipher: String, lines: Int? = nil) -> String {
        var bytes = Array("openssh-key-v1".utf8) + [0]
        bytes += withUnsafeBytes(of: UInt32(cipher.utf8.count).bigEndian, Array.init)
        bytes += Array(cipher.utf8)
        bytes += Array(repeating: 7, count: 200)
        let body = Data(bytes).base64EncodedString()
        let characters = Array(body)
        var wrapped = stride(from: 0, to: characters.count, by: 70).map { offset in
            String(characters[offset ..< min(offset + 70, characters.count)])
        }
        if let lines {
            wrapped = Array(wrapped.prefix(lines))
        }
        return (["-----BEGIN OPENSSH PRIVATE KEY-----"] + wrapped + ["-----END OPENSSH PRIVATE KEY-----", ""]).joined(separator: "\n")
    }
}
