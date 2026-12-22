//
//  PasswordStoreTest.swift
//  PassServicesTests
//
//  Created by Mingshen Sun on 13/4/2020.
//  Copyright © 2020 Bob Sun. All rights reserved.
//

import Foundation
import PassCore
import PassCrypto
import PassGit
import PassStorage
import PassTestKeys
import PassTestSupport
import XCTest

@testable import PassServices

@MainActor
final class PasswordStoreTest: XCTestCase {
    private let localRepoURL: URL = Globals.sharedContainerURL.appendingPathComponent("Library/password-store-test/")

    private var environment: AppEnvironment!
    private var passwordStore: PasswordStore!

    override func setUp() async throws {
        try await super.setUp()
        let settings = InMemorySettings()
        environment = AppEnvironment(
            settings: settings,
            keychain: InMemoryAppKeychain(),
            persistence: .forUnitTests(),
            pasteboard: TestPasteboard(),
            repositoryURL: localRepoURL
        )
        passwordStore = environment.passwordStore
    }

    override func tearDown() async throws {
        await passwordStore.erase()
        passwordStore = nil
        environment = nil

        try await super.tearDown()
    }

    func testInitPasswordEntityCoreData() async throws {
        try await cloneRepository(.withGPGID)

        XCTAssertEqual(passwordStore.numberOfPasswords, 4)
        let numberOfCommits = await passwordStore.numberOfCommits
        XCTAssertEqual(numberOfCommits, 16)
        let numberOfLocalCommits = await passwordStore.numberOfLocalCommits
        XCTAssertEqual(numberOfLocalCommits, 0)

        let entity = passwordStore.fetchPasswordEntity(with: "personal/github.com.gpg")
        XCTAssertEqual(entity!.path, "personal/github.com.gpg")
        XCTAssertEqual(entity!.name, "github.com")
        XCTAssertTrue(entity!.isSynced)
        XCTAssertEqual(entity!.parent!.name, "personal")

        XCTAssertNotNil(passwordStore.fetchPasswordEntity(with: "family/amazon.com.gpg"))
        XCTAssertNotNil(passwordStore.fetchPasswordEntity(with: "work/github.com.gpg"))
        XCTAssertNotNil(passwordStore.fetchPasswordEntity(with: "shared/github.com.gpg"))

        let dirEntity = passwordStore.fetchPasswordEntity(with: "shared")
        XCTAssertNotNil(dirEntity)
        XCTAssertTrue(dirEntity!.isDir)
        XCTAssertEqual(dirEntity!.name, "shared")
        XCTAssertEqual(dirEntity!.children.count, 1)
    }

    func testEraseStoreData() async throws {
        try await cloneRepository(.withGPGID)
        XCTAssertTrue(FileManager.default.fileExists(atPath: localRepoURL.path))
        XCTAssertGreaterThan(passwordStore.numberOfPasswords, 0)
        XCTAssertTrue(passwordStore.isRepositoryOpen)

        let events = passwordStore.events()
        await passwordStore.eraseStoreData()

        XCTAssertFalse(FileManager.default.fileExists(atPath: localRepoURL.path))
        XCTAssertEqual(passwordStore.numberOfPasswords, 0)
        XCTAssertFalse(passwordStore.isRepositoryOpen)
        await assertEvents([.updated, .erased], in: events)
    }

    func testErase() async throws {
        try await cloneRepository(.withGPGID)
        try await importSinglePGPKey()
        environment.settings.gitSignatureName = "Test User"
        environment.passcodeLock.save(passcode: "1234")

        XCTAssertGreaterThan(passwordStore.numberOfPasswords, 0)
        XCTAssertTrue(environment.keychain.contains(key: PGPKey.PUBLIC.getKeychainKey()))
        XCTAssertEqual(environment.settings.gitSignatureName, "Test User")
        XCTAssertTrue(environment.passcodeLock.hasPasscode)
        let isInitializedBefore = await environment.pgpAgent.isInitialized
        XCTAssertTrue(isInitializedBefore)

        let events = passwordStore.events()
        await passwordStore.erase()

        XCTAssertEqual(passwordStore.numberOfPasswords, 0)
        XCTAssertFalse(environment.keychain.contains(key: PGPKey.PUBLIC.getKeychainKey()))
        XCTAssertNil(environment.settings.gitSignatureName)
        XCTAssertFalse(environment.passcodeLock.hasPasscode)
        let isInitializedAfter = await environment.pgpAgent.isInitialized
        XCTAssertFalse(isInitializedAfter)
        await assertEvents([.updated, .erased], in: events)
    }

    func testEraseIsAnnouncedAfterTheKeysAreGone() async throws {
        try await importSinglePGPKey()
        let agent = environment.pgpAgent
        let events = passwordStore.events()
        let wasInitialized = Task.detached(priority: .high) {
            for await event in events where event == .erased {
                return await agent.isInitialized
            }
            return true
        }

        await passwordStore.erase()

        let isInitialized = await wasInitialized.value
        XCTAssertFalse(isInitialized)
    }

    func testFetchPasswordEntityCoreDataByParent() async throws {
        try await cloneRepository(.withGPGID)

        let rootChildren = passwordStore.fetchPasswordEntityCoreData(parent: nil)
        XCTAssertGreaterThan(rootChildren.count, 0)
        rootChildren.forEach { entity in
            XCTAssertTrue(entity.isDir)
        }

        let personalDir = passwordStore.fetchPasswordEntity(with: "personal")
        let personalChildren = passwordStore.fetchPasswordEntityCoreData(parent: personalDir)
        XCTAssertEqual(personalChildren.count, 1)
        XCTAssertEqual(personalChildren.first?.name, "github.com")
    }

    func testFetchPasswordEntityCoreDataWithDir() async throws {
        try await cloneRepository(.withGPGID)

        let allPasswords = passwordStore.fetchPasswordEntityCoreData(withDir: false)
        XCTAssertEqual(allPasswords.count, 4)
        allPasswords.forEach { entity in
            XCTAssertFalse(entity.isDir)
        }
    }

    func testAddPassword() async throws {
        try await cloneRepository(.empty)
        try await importSinglePGPKey()
        let numCommitsBefore = await passwordStore.numberOfCommits!
        let numLocalCommitsBefore = await passwordStore.numberOfLocalCommits

        let password1 = Password(name: "test1", path: "test1.gpg", plainText: "foobar")
        let password2 = Password(name: "test2", path: "test2.gpg", plainText: "hello world")
        let password3 = Password(name: "test3", path: "folder/test3.gpg", plainText: "lorem ipsum")
        let password4 = Password(name: "test4", path: "test4.gpg", plainText: "you are valuable and you matter")

        for password in [password1, password2, password3, password4] {
            let events = passwordStore.events()

            let savedEntity = try await passwordStore.add(password: password)

            XCTAssertEqual(savedEntity!.name, password.name)
            await assertEvents([.updated], in: events)
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: localRepoURL.appendingPathComponent("test1.gpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: localRepoURL.appendingPathComponent("test2.gpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: localRepoURL.appendingPathComponent("folder").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: localRepoURL.appendingPathComponent("folder/test3.gpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: localRepoURL.appendingPathComponent("test4.gpg").path))

        let numberOfCommits = await passwordStore.numberOfCommits
        XCTAssertEqual(numberOfCommits!, numCommitsBefore + 4)
        let numberOfLocalCommits = await passwordStore.numberOfLocalCommits
        XCTAssertEqual(numberOfLocalCommits, numLocalCommitsBefore + 4)
    }

    func testAddAndDecryptRoundTrip() async throws {
        try await cloneRepository(.empty)
        try await importSinglePGPKey()

        let password = Password(name: "test", path: "test.gpg", plainText: "foobar")
        let savedEntity = try await passwordStore.add(password: password)

        let decryptedPassword = try await decrypt(path: savedEntity!.path)
        XCTAssertEqual(decryptedPassword.plainText, "foobar")
    }

    func testAddDuplicateKeepsExistingPassword() async throws {
        try await cloneRepository(.empty)
        try await importSinglePGPKey()
        _ = try await passwordStore.add(password: Password(name: "test", path: "test.gpg", plainText: "foobar"))
        let numLocalCommitsBefore = await passwordStore.numberOfLocalCommits

        await assertThrowsError {
            try await passwordStore.add(password: Password(name: "test", path: "test.gpg", plainText: "other"))
        } check: { error in
            XCTAssertEqual(error as? AppError, .passwordDuplicated)
        }

        let decrypted = try await decrypt(path: "test.gpg")
        XCTAssertEqual(decrypted.plainText, "foobar")
        let numberOfLocalCommits = await passwordStore.numberOfLocalCommits
        XCTAssertEqual(numberOfLocalCommits, numLocalCommitsBefore)
    }

    func testDecryptFromBackgroundThread() async throws {
        try await cloneRepository(.empty)
        try await importSinglePGPKey()
        let addedEntity = try await passwordStore.add(password: Password(name: "test", path: "dir/test.gpg", plainText: "foobar"))
        nonisolated(unsafe) let savedEntity = try XCTUnwrap(addedEntity)

        let (plainText, name, path) = try await Task.detached { [passwordStore] in
            let provider = TestPassphraseProvider.testKeys
            let byPath = try await passwordStore!.decrypt(path: "dir/test.gpg", passphraseProvider: provider)
            let byEntity = try await passwordStore!.decrypt(passwordEntity: savedEntity, passphraseProvider: provider)
            return (byPath.plainText, byPath.name, byEntity.path)
        }.value
        XCTAssertEqual(plainText, "foobar")
        XCTAssertEqual(name, "test")
        XCTAssertEqual(path, "dir/test.gpg")
    }

    func testDecryptAsksForPassphraseAndRemembersIt() async throws {
        try await cloneRepository(.empty)
        try await importSinglePGPKey()
        _ = try await passwordStore.add(password: Password(name: "test", path: "test.gpg", plainText: "foobar"))
        environment.settings.isRememberPGPPassphraseOn = true
        let passphraseKey = AppKeychain.getPGPKeyPassphraseKey(keyID: "")
        environment.keychain.removeContent(for: passphraseKey)

        let provider = TestPassphraseProvider.testKeys
        let decrypted = try await passwordStore.decrypt(path: "test.gpg", passphraseProvider: provider)

        XCTAssertEqual(decrypted.plainText, "foobar")
        XCTAssertEqual(provider.requests, [TestPassphraseProvider.Request(request: .pgpKey(keyID: ""), prefill: nil)])
        XCTAssertEqual(environment.keychain.get(for: passphraseKey), requestPGPKeyPassphrase(keyID: ""))
    }

    func testDeletePassword() async throws {
        try await cloneRepository(.withGPGID)
        let numCommitsBefore = await passwordStore.numberOfCommits!
        let numLocalCommitsBefore = await passwordStore.numberOfLocalCommits

        let events = passwordStore.events()

        let entity = passwordStore.fetchPasswordEntity(with: "personal/github.com.gpg")
        try await passwordStore.delete(passwordEntity: entity!)

        XCTAssertNil(passwordStore.fetchPasswordEntity(with: "personal/github.com.gpg"))
        XCTAssertNil(passwordStore.fetchPasswordEntity(with: "personal"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: localRepoURL.appendingPathComponent("personal").path))
        let numberOfCommits = await passwordStore.numberOfCommits
        XCTAssertEqual(numberOfCommits!, numCommitsBefore + 1)
        let numberOfLocalCommits = await passwordStore.numberOfLocalCommits
        XCTAssertEqual(numberOfLocalCommits, numLocalCommitsBefore + 1)
        await assertEvents([.updated], in: events)
    }

    func testDeletePasswordKeepsFileSystemFolderIfNotEmpty() async throws {
        try await cloneRepository(.withGPGID)

        // /work contains .gpg-id in addition to a password file
        let entity = passwordStore.fetchPasswordEntity(with: "work/github.com.gpg")
        try await passwordStore.delete(passwordEntity: entity!)

        XCTAssertFalse(FileManager.default.fileExists(atPath: localRepoURL.appendingPathComponent("work/github.com.gpg").path))
        XCTAssertNil(passwordStore.fetchPasswordEntity(with: "work/github.com.gpg"))
        XCTAssertNil(passwordStore.fetchPasswordEntity(with: "work"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: localRepoURL.appendingPathComponent("work/.gpg-id").path))
    }

    func testDeleteEmptyDirectory() async throws {
        try await cloneRepository(.emptyDirs)
        let numCommitsBefore = await passwordStore.numberOfCommits!
        let numLocalCommitsBefore = await passwordStore.numberOfLocalCommits

        let events = passwordStore.events()

        // Note: the directory isn't truely empty since Git doesn't track empty directories,
        // but it should be treated as empty by the app since it contains only hidden files
        let entityToDelete = passwordStore.fetchPasswordEntity(with: "empty-dir")
        XCTAssertNotNil(entityToDelete)
        try await passwordStore.delete(passwordEntity: entityToDelete!)

        XCTAssertNil(passwordStore.fetchPasswordEntity(with: "empty-dir"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: localRepoURL.appendingPathComponent("empty-dir/.gitkeep").path))
        let numberOfCommits = await passwordStore.numberOfCommits
        XCTAssertEqual(numberOfCommits!, numCommitsBefore + 1)
        let numberOfLocalCommits = await passwordStore.numberOfLocalCommits
        XCTAssertEqual(numberOfLocalCommits, numLocalCommitsBefore + 1)
        await assertEvents([.updated], in: events)
    }

    func testDeleteNonEmptyDirectoryFails() async throws {
        try await cloneRepository(.withGPGID)
        let numCommitsBefore = await passwordStore.numberOfCommits!
        let numLocalCommitsBefore = await passwordStore.numberOfLocalCommits

        let events = passwordStore.events()

        let entity = passwordStore.fetchPasswordEntity(with: "personal")
        await assertThrowsError {
            try await passwordStore.delete(passwordEntity: entity!)
        } check: { error in
            XCTAssertTrue(error is AppError, "Unexpected error type: \(type(of: error))")
            XCTAssertEqual(error as? AppError, .cannotDeleteNonEmptyDirectory)
        }

        XCTAssertNotNil(passwordStore.fetchPasswordEntity(with: "personal/github.com.gpg"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: localRepoURL.appendingPathComponent("personal/github.com.gpg").path))
        let numberOfCommits = await passwordStore.numberOfCommits
        XCTAssertEqual(numberOfCommits!, numCommitsBefore)
        let numberOfLocalCommits = await passwordStore.numberOfLocalCommits
        XCTAssertEqual(numberOfLocalCommits, numLocalCommitsBefore)
        await assertEvents([], in: events)
    }

    func testEditPasswordValue() async throws {
        try await cloneRepository(.withGPGID)
        try await importSinglePGPKey()
        let numCommitsBefore = await passwordStore.numberOfCommits!
        let numLocalCommitsBefore = await passwordStore.numberOfLocalCommits
        let entity = passwordStore.fetchPasswordEntity(with: "personal/github.com.gpg")!

        let events = passwordStore.events()

        let editedPassword = Password(name: entity.name, path: entity.path, plainText: "editedpassword")
        editedPassword.changed = PasswordChange.content.rawValue
        let editedEntity = try await passwordStore.edit(passwordEntity: entity, password: editedPassword)

        XCTAssertNotNil(editedEntity)
        XCTAssertEqual(editedEntity!.name, "github.com")
        XCTAssertFalse(editedEntity!.isSynced)
        let decrypted = try await decrypt(path: "personal/github.com.gpg")
        XCTAssertEqual(decrypted.plainText, "editedpassword")
        let numberOfCommits = await passwordStore.numberOfCommits
        XCTAssertEqual(numberOfCommits!, numCommitsBefore + 1)
        let numberOfLocalCommits = await passwordStore.numberOfLocalCommits
        XCTAssertEqual(numberOfLocalCommits, numLocalCommitsBefore + 1)
        await assertEvents([.updated], in: events)
    }

    func testMovePassword() async throws {
        try await cloneRepository(.withGPGID)
        try await importSinglePGPKey()
        let numCommitsBefore = await passwordStore.numberOfCommits!
        let numLocalCommitsBefore = await passwordStore.numberOfLocalCommits
        let entity = passwordStore.fetchPasswordEntity(with: "personal/github.com.gpg")!

        let events = passwordStore.events()

        let editedPassword = Password(name: "new name", path: "new name.gpg", plainText: "passwordforpersonal\n")
        editedPassword.changed = PasswordChange.path.rawValue
        let editedEntity = try await passwordStore.edit(passwordEntity: entity, password: editedPassword)

        XCTAssertEqual(editedEntity!.name, "new name")
        XCTAssertFalse(editedEntity!.isSynced)
        let decrypted = try await decrypt(path: "new name.gpg")
        XCTAssertEqual(decrypted.plainText, "passwordforpersonal\n")
        XCTAssertNil(passwordStore.fetchPasswordEntity(with: "personal/github.com.gpg"))
        let numberOfCommits = await passwordStore.numberOfCommits
        XCTAssertEqual(numberOfCommits!, numCommitsBefore + 1)
        let numberOfLocalCommits = await passwordStore.numberOfLocalCommits
        XCTAssertEqual(numberOfLocalCommits, numLocalCommitsBefore + 1)
        await assertEvents([.updated], in: events)
    }

    func testEditValueAndMovePassword() async throws {
        try await cloneRepository(.withGPGID)
        try await importSinglePGPKey()
        let numCommitsBefore = await passwordStore.numberOfCommits!
        let entity = passwordStore.fetchPasswordEntity(with: "personal/github.com.gpg")!

        let editedPassword = Password(name: entity.name, path: entity.path, plainText: "")
        editedPassword.updatePassword(name: "new name", path: "dir/new name.gpg", plainText: "editedpassword")
        let editedEntity = try await passwordStore.edit(passwordEntity: entity, password: editedPassword)

        XCTAssertEqual(editedEntity!.path, "dir/new name.gpg")
        let decrypted = try await decrypt(path: "dir/new name.gpg")
        XCTAssertEqual(decrypted.plainText, "editedpassword")
        XCTAssertNil(passwordStore.fetchPasswordEntity(with: "personal/github.com.gpg"))
        let numberOfCommits = await passwordStore.numberOfCommits
        XCTAssertEqual(numberOfCommits!, numCommitsBefore + 2)
    }

    func testEditDirectoryFails() async throws {
        try await cloneRepository(.withGPGID)
        try await importSinglePGPKey()
        let numCommitsBefore = await passwordStore.numberOfCommits!

        let directoryEntity = passwordStore.fetchPasswordEntity(with: "personal")!
        let editedPassword = Password(name: "new name", path: "new name", plainText: "")
        editedPassword.changed = PasswordChange.path.rawValue
        await assertThrowsError {
            try await passwordStore.edit(passwordEntity: directoryEntity, password: editedPassword)
        } check: { error in
            XCTAssertTrue(error is AppError, "Unexpected error type: \(type(of: error))")
            XCTAssertEqual(error as? AppError, .other(message: "Cannot edit a directory"))
        }

        XCTAssertNotNil(passwordStore.fetchPasswordEntity(with: "personal"))
        let numberOfCommits = await passwordStore.numberOfCommits
        XCTAssertEqual(numberOfCommits!, numCommitsBefore)
    }

    func testReset() async throws {
        try await cloneRepository(.withGPGID)
        try await importSinglePGPKey()
        let numCommitsBefore = await passwordStore.numberOfCommits!
        let numLocalCommitsBefore = await passwordStore.numberOfLocalCommits

        _ = try await passwordStore.add(password: Password(name: "test", path: "test.gpg", plainText: "foobar"))
        try await passwordStore.delete(passwordEntity: passwordStore.fetchPasswordEntity(with: "personal/github.com.gpg")!)

        let events = passwordStore.events()
        let numDroppedCommits = try await passwordStore.reset()

        XCTAssertEqual(numDroppedCommits, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: localRepoURL.appendingPathComponent("test.gpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: localRepoURL.appendingPathComponent("personal/github.com.gpg").path))
        let numberOfCommits = await passwordStore.numberOfCommits
        XCTAssertEqual(numberOfCommits!, numCommitsBefore)
        let numberOfLocalCommits = await passwordStore.numberOfLocalCommits
        XCTAssertEqual(numberOfLocalCommits, numLocalCommitsBefore)
        await assertEvents([.updated, .localChangesDiscarded], in: events)
    }

    func testPush() async throws {
        let remoteURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).git")
        try FileManager.default.copyItem(at: RemoteRepo.empty.url, to: remoteURL)
        defer { try? FileManager.default.removeItem(at: remoteURL) }
        // empty in the fixture, so not kept by git
        try FileManager.default.createDirectory(at: remoteURL.appendingPathComponent("objects/pack"), withIntermediateDirectories: true)
        try await passwordStore.cloneRepository(remoteRepoURL: remoteURL, branchName: RemoteRepo.empty.branchName)
        try await importSinglePGPKey()
        _ = try await passwordStore.add(password: Password(name: "test", path: "test.gpg", plainText: "foobar"))

        let events = passwordStore.events()
        try await passwordStore.pushRepository(options: GitCredentialOptions())

        let numberOfLocalCommits = await passwordStore.numberOfLocalCommits
        XCTAssertEqual(numberOfLocalCommits, 0)
        await assertEvents([.pushed], in: events)
    }

    // MARK: - .gpg-id support

    func testCloneAndDecryptMultiKeys() async throws {
        try await cloneRepository(.withGPGID)
        try await importMultiplePGPKeys()

        environment.settings.isEnableGPGIDOn = true

        [
            ("work/github.com", "4712286271220DB299883EA7062E678DA1024DAE"),
            ("personal/github.com", "787EAE1A5FA3E749AA34CC6AA0645EBED862027E"),
        ].forEach { path, id in
            let keyID = passwordStore.crypto.gpgID(for: localRepoURL.appendingPathComponent(path))
            XCTAssertEqual(keyID, id)
        }

        let personal = try await decrypt(path: "personal/github.com.gpg")
        XCTAssertEqual(personal.plainText, "passwordforpersonal\n")

        let work = try await decrypt(path: "work/github.com.gpg")
        XCTAssertEqual(work.plainText, "passwordforwork\n")

        let testPassword = Password(name: "test", path: "test.gpg", plainText: "testpassword")
        let testPasswordEntity = try await passwordStore.add(password: testPassword)!
        let testPasswordPlain = try await decrypt(path: testPasswordEntity.path)
        XCTAssertEqual(testPasswordPlain.plainText, "testpassword")
    }

    func testEditValueAndMoveOntoExistingPasswordChangesNothing() async throws {
        try await cloneRepository(.withGPGID)
        try await importMultiplePGPKeys()
        environment.settings.isEnableGPGIDOn = true
        let numCommitsBefore = await passwordStore.numberOfCommits!
        let fileURL = localRepoURL.appendingPathComponent("personal/github.com.gpg")
        let dataBefore = try Data(contentsOf: fileURL)
        let entity = passwordStore.fetchPasswordEntity(with: "personal/github.com.gpg")!

        let events = passwordStore.events()

        let editedPassword = Password(name: entity.name, path: entity.path, plainText: "")
        editedPassword.updatePassword(name: "github.com", path: "work/github.com.gpg", plainText: "editedpassword")
        await assertThrowsError {
            try await passwordStore.edit(passwordEntity: entity, password: editedPassword)
        } check: { error in
            XCTAssertEqual(error as? AppError, .passwordDuplicated)
        }

        XCTAssertEqual(try Data(contentsOf: fileURL), dataBefore)
        let numberOfCommits = await passwordStore.numberOfCommits
        XCTAssertEqual(numberOfCommits!, numCommitsBefore)
        XCTAssertTrue(passwordStore.fetchPasswordEntity(with: "personal/github.com.gpg")!.isSynced)
        let personal = try await decrypt(path: "personal/github.com.gpg")
        XCTAssertEqual(personal.plainText, "passwordforpersonal\n")
        await assertEvents([], in: events)
    }

    func testAddPasswordWithoutGPGIDFile() async throws {
        try await cloneRepository(.empty)
        try await importSinglePGPKey()
        try FileManager.default.removeItem(at: localRepoURL.appendingPathComponent(".gpg-id"))

        for isEnableGPGIDOn in [false, true] {
            environment.settings.isEnableGPGIDOn = isEnableGPGIDOn
            let path = "dir/test-\(isEnableGPGIDOn).gpg"
            _ = try await passwordStore.add(password: Password(name: "test", path: path, plainText: "foobar"))

            let decrypted = try await decrypt(path: path)
            XCTAssertEqual(decrypted.plainText, "foobar")
        }
    }

    // MARK: - Helpers

    private enum RemoteRepo {
        case empty
        case emptyDirs
        case withGPGID

        var url: URL {
            switch self {
            case .empty:
                Bundle.module.resourceURL!.appendingPathComponent("Fixtures/password-store-empty.git")
            case .emptyDirs:
                Bundle.module.resourceURL!.appendingPathComponent("Fixtures/password-store-empty-dirs.git")
            case .withGPGID:
                Bundle.module.resourceURL!.appendingPathComponent("Fixtures/password-store-with-gpgid.git")
            }
        }

        var branchName: String {
            switch self {
            case .empty:
                "main"
            case .emptyDirs:
                "main"
            case .withGPGID:
                "master"
            }
        }
    }

    private func cloneRepository(_ remote: RemoteRepo) async throws {
        let events = passwordStore.events()

        try await passwordStore.cloneRepository(remoteRepoURL: remote.url, branchName: remote.branchName)

        XCTAssertTrue(FileManager.default.fileExists(atPath: localRepoURL.path))
        await assertEvents([.updated], in: events)
    }

    /// Compares with everything sent to `events` so far.
    private func assertEvents(_ expected: [PasswordStoreEvent], in events: AsyncStream<PasswordStoreEvent>, line: UInt = #line) async {
        passwordStore.eventBroadcaster.finish()
        let received = await events.reduce(into: []) { @Sendable in $0.append($1) }
        XCTAssertEqual(received, expected, line: line)
    }

    private func importSinglePGPKey() async throws {
        let keychain = environment.keychain
        try KeyFileManager(keyType: PGPKey.PUBLIC, keyPath: "", keyHandler: keychain.add).importKey(from: RSA4096.publicKey)
        try KeyFileManager(keyType: PGPKey.PRIVATE, keyPath: "", keyHandler: keychain.add).importKey(from: RSA4096.privateKey)
        try await environment.pgpAgent.initKeys()
    }

    private func importMultiplePGPKeys() async throws {
        let keychain = environment.keychain
        try KeyFileManager(keyType: PGPKey.PUBLIC, keyPath: "", keyHandler: keychain.add).importKey(from: RSA2048_RSA4096.publicKeys)
        try KeyFileManager(keyType: PGPKey.PRIVATE, keyPath: "", keyHandler: keychain.add).importKey(from: RSA2048_RSA4096.privateKeys)
        try await environment.pgpAgent.initKeys()
    }

    private func decrypt(path: String, keyID: String? = nil) async throws -> Password {
        let entity = passwordStore.fetchPasswordEntity(with: path)!
        return try await passwordStore.decrypt(passwordEntity: entity, passphraseProvider: TestPassphraseProvider.testKeys, keyID: keyID)
    }
}
