//
//  PasswordStore.swift
//  PassServices
//
//  Created by Mingshen Sun on 19/1/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import Foundation
import PassCore
import PassCrypto
import PassGit
import PassStorage

/// Facade over the password store services: keeps the working copy, the index and the observers in step.
public final class PasswordStore: Sendable {
    private static let dateFormatter: DateFormatter = {
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .short
        dateFormatter.timeStyle = .short
        return dateFormatter
    }()

    public let repository: RepositoryService
    public let crypto: PasswordCrypto
    public let index: PasswordIndex
    public let secrets: SecretsStore

    private let settings: Settings
    private let pgpAgent: PGPAgent
    private let passcodeLock: PasscodeLock
    let eventBroadcaster = EventBroadcaster<PasswordStoreEvent>()

    public init(
        url: URL,
        settings: Settings,
        index: PasswordIndex,
        secrets: SecretsStore,
        pgpAgent: PGPAgent,
        passcodeLock: PasscodeLock
    ) {
        self.repository = RepositoryService(storeURL: url, settings: settings)
        self.crypto = PasswordCrypto(storeURL: url, pgpAgent: pgpAgent, settings: settings)
        self.index = index
        self.secrets = secrets
        self.settings = settings
        self.pgpAgent = pgpAgent
        self.passcodeLock = passcodeLock
    }

    /// The changes of this store in this process from now on.
    public func events() -> AsyncStream<PasswordStoreEvent> {
        eventBroadcaster.stream()
    }

    // MARK: - Repository

    public var storeURL: URL {
        repository.storeURL
    }

    /// Whether there is a repository to commit to.
    public var isRepositoryOpen: Bool {
        repository.isOpen
    }

    /// `nil` when the configured name or email is not a valid git signature.
    public var gitSignatureForNow: GitSignature? {
        repository.signatureForNow
    }

    public var sizeOfRepositoryByteCount: UInt64 {
        repository.sizeInBytes
    }

    public var numberOfCommits: Int? {
        get async {
            await repository.numberOfCommits
        }
    }

    public var numberOfLocalCommits: Int {
        get async {
            await (try? repository.localCommits()).map(\.count) ?? 0
        }
    }

    public var lastSyncedTime: Date? {
        settings.lastSyncedTime
    }

    public var lastSyncedTimeString: String {
        guard let date = lastSyncedTime else {
            return "SyncAgain?".localize()
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    public func repositoryExists() -> Bool {
        repository.exists
    }

    public func getRecentCommits(count: Int) async throws -> [GitCommit] {
        try await repository.recentCommits(count: count)
    }

    public func getLatestUpdateInfo(path: String) async -> String {
        guard let lastCommitDate = try? await repository.lastCommitDate(path: path) else {
            return "Unknown".localize()
        }
        if Date().timeIntervalSince(lastCommitDate) <= 60 {
            return "JustNow".localize()
        }
        return Self.dateFormatter.string(from: lastCommitDate)
    }

    @MainActor
    public func cloneRepository(
        remoteRepoURL: URL,
        branchName: String,
        options: GitCredentialOptions = GitCredentialOptions(),
        transferProgressBlock: @escaping TransferProgressHandler = { _, _ in },
        checkoutProgressBlock: @escaping CheckoutProgressHandler = { _ in }
    ) async throws {
        secrets.gitPassword = nil
        secrets.gitSSHPrivateKeyPassphrase = nil
        do {
            try await repository.clone(
                from: remoteRepoURL,
                branchName: branchName,
                options: options,
                transferProgressBlock: transferProgressBlock,
                checkoutProgressBlock: checkoutProgressBlock
            )
        } catch {
            settings.lastSyncedTime = nil
            await index.deleteAll()
            eventBroadcaster.send(.updated)
            throw error
        }
        settings.lastSyncedTime = Date()
        await index.rebuild(from: storeURL)
        eventBroadcaster.send(.updated)
    }

    @MainActor
    public func pullRepository(
        options: GitCredentialOptions,
        progressBlock: @escaping TransferProgressHandler = { _, _ in }
    ) async throws {
        try await repository.pull(options: options, progressBlock: progressBlock)
        settings.lastSyncedTime = Date()
        await index.rebuild(from: storeURL)
        eventBroadcaster.send(.updated)
    }

    public func pushRepository(
        options: GitCredentialOptions,
        transferProgressBlock: @escaping PushProgressHandler = { _, _ in }
    ) async throws {
        try await repository.push(options: options, transferProgressBlock: transferProgressBlock)
        eventBroadcaster.send(.pushed)
    }

    /// Discards the local commits and returns how many there were.
    @MainActor
    public func reset() async throws -> Int {
        let localCommitsCount = try await repository.reset()
        await index.rebuild(from: storeURL)

        eventBroadcaster.send(.updated)
        eventBroadcaster.send(.localChangesDiscarded)
        return localCommitsCount
    }

    // MARK: - Index

    public var numberOfPasswords: Int {
        index.numberOfPasswords
    }

    public func fetchPasswordEntityCoreData(parent: PasswordEntity?) -> [PasswordEntity] {
        index.children(of: parent)
    }

    public func fetchPasswordEntityCoreData(withDir _: Bool) -> [PasswordEntity] {
        index.allPasswords()
    }

    public func fetchUnsyncedPasswords() -> [PasswordEntity] {
        index.unsyncedEntities()
    }

    public func fetchPasswordEntity(with path: String) -> PasswordEntity? {
        index.entity(path: path)
    }

    // MARK: - Passwords

    @MainActor
    public func add(password: Password, keyID: String? = nil) async throws -> PasswordEntity? {
        guard await !index.contains(password) else {
            throw AppError.passwordDuplicated
        }
        let path = password.path
        let encryptedData = try await crypto.encrypt(password.plainData, path: path, keyID: keyID)
        try await repository.save(encryptedData, at: path, message: "AddPassword.".localize(path))
        let newPasswordEntity = await indexCommitted(password)
        eventBroadcaster.send(.updated)
        return newPasswordEntity
    }

    @MainActor
    public func delete(passwordEntity: PasswordEntity) async throws {
        if !passwordEntity.children.isEmpty {
            throw AppError.cannotDeleteNonEmptyDirectory
        }

        let path = passwordEntity.path
        try await repository.delete(path: path, isDirectory: passwordEntity.isDir, message: "RemovePassword.".localize(path))
        await index.delete(path: path)
        eventBroadcaster.send(.updated)
    }

    /// With an `expectedFile`, changed content only replaces that encrypted file; throws `FileChangedError` if it is another one.
    /// `didWrite` gets the new encrypted file if this edit wrote it, even if the edit fails afterwards.
    @MainActor
    public func edit(
        passwordEntity: PasswordEntity,
        password: Password,
        keyID: String? = nil,
        replacing expectedFile: Data? = nil,
        didWrite: (Data) -> Void = { _ in }
    ) async throws -> PasswordEntity? {
        guard !passwordEntity.isDir else {
            // caller should ensure this, so this is not a user-facing error
            throw AppError.other(message: "Cannot edit a directory")
        }

        var newPasswordEntity: PasswordEntity? = passwordEntity
        let oldPath = passwordEntity.path
        let newPath = password.path
        let isContentChanged = password.changed & PasswordChange.content.rawValue != 0
        let isRenamed = password.changed & PasswordChange.path.rawValue != 0

        if isRenamed, await index.contains(password) {
            throw AppError.passwordDuplicated
        }

        if isContentChanged {
            let encryptedData = try await crypto.encrypt(password.plainData, path: newPath, keyID: keyID)
            defer {
                // Every encryption gives other data, so the same data can only come from this edit.
                if (try? Data(contentsOf: storeURL.appendingPathComponent(oldPath))) == encryptedData {
                    didWrite(encryptedData)
                }
            }
            try await repository.save(encryptedData, at: oldPath, message: "EditPassword.".localize(oldPath), replacing: expectedFile)
            newPasswordEntity = await index.markUnsynced(path: oldPath) ?? passwordEntity
        }

        if isRenamed {
            do {
                try await repository.move(from: oldPath, to: newPath, message: "RenamePassword.".localize(oldPath, newPath))
            } catch {
                if isContentChanged {
                    eventBroadcaster.send(.updated)
                }
                throw error
            }
            newPasswordEntity = await indexCommitted(password)
            await index.delete(path: oldPath)
        }
        password.changed = 0
        eventBroadcaster.send(.updated)
        return newPasswordEntity
    }

    /// Indexes a password that is already in the working copy, where a concurrent rebuild may have found it before.
    @MainActor
    private func indexCommitted(_ password: Password) async -> PasswordEntity? {
        if let entity = try? await index.insert(password) {
            return entity
        }
        return await index.markUnsynced(path: password.path)
    }

    /// Safe to call from any context: entity attributes are read on the context's queue.
    public nonisolated(nonsending) func decrypt(passwordEntity: PasswordEntity, passphraseProvider: PassphraseProvider, keyID: String? = nil) async throws -> sending Password {
        let (name, path) = await index.nameAndPath(of: passwordEntity)
        return try await crypto.decrypt(name: name, path: path, passphraseProvider: passphraseProvider, keyID: keyID)
    }

    /// Safe to call from any context, like `decrypt(passwordEntity:passphraseProvider:keyID:)`.
    public func decrypt(path: String, passphraseProvider: PassphraseProvider, keyID: String? = nil) async throws -> sending Password {
        let name = await index.name(path: path)
        guard let name else {
            throw AppError.decryption
        }
        return try await crypto.decrypt(name: name, path: path, passphraseProvider: passphraseProvider, keyID: keyID)
    }

    // MARK: - Secrets and erasing

    public var gitPassword: String? {
        get { secrets.gitPassword }
        set { secrets.gitPassword = newValue }
    }

    public var gitSSHPrivateKeyPassphrase: String? {
        get { secrets.gitSSHPrivateKeyPassphrase }
        set { secrets.gitSSHPrivateKeyPassphrase = newValue }
    }

    public func removeGitSSHKeys() {
        try? FileManager.default.removeItem(atPath: Globals.gitSSHPrivateKeyPath)
        settings.gitSSHKeySource = nil
        settings.gitSSHPrivateKeyArmor = nil
        settings.gitSSHPrivateKeyURL = nil
        secrets.removeGitSSHPrivateKey()
    }

    /// Deletes the working copy and the index.
    @MainActor
    public func eraseStoreData() async {
        await removeStoreData()
        sendErased()
    }

    /// Deletes the store, every secret and all settings.
    @MainActor
    public func erase() async {
        await removeStoreData()
        secrets.removeAll()
        settings.removeAll()

        passcodeLock.delete()
        await pgpAgent.uninitKeys()
        sendErased()
    }

    @MainActor
    private func removeStoreData() async {
        repository.removeWorkingCopy()
        await index.deleteAll()
    }

    private func sendErased() {
        eventBroadcaster.send(.updated)
        eventBroadcaster.send(.erased)
    }
}
