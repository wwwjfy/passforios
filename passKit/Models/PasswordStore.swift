//
//  PasswordStore.swift
//  passKit
//
//  Created by Mingshen Sun on 19/1/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import Foundation

/// Facade over the password store services: keeps the working copy, the index and the notifications in step.
public class PasswordStore {
    public static let shared = PasswordStore()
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

    private let notificationCenter = NotificationCenter.default

    init(url: URL = Globals.repositoryURL, index: PasswordIndex = PasswordIndex(), secrets: SecretsStore = SecretsStore()) {
        self.repository = RepositoryService(storeURL: url)
        self.crypto = PasswordCrypto(storeURL: url)
        self.index = index
        self.secrets = secrets

        // Migration
        importExistingKeysIntoKeychain()
    }

    private func importExistingKeysIntoKeychain() {
        // App Store update: v0.5.1 -> v0.6.0
        try? KeyFileManager(keyType: PGPKey.PUBLIC, keyPath: Globals.pgpPublicKeyPath).importKeyFromFileSharing()
        try? KeyFileManager(keyType: PGPKey.PRIVATE, keyPath: Globals.pgpPrivateKeyPath).importKeyFromFileSharing()
        try? KeyFileManager(keyType: SSHKey.PRIVATE, keyPath: Globals.gitSSHPrivateKeyPath).importKeyFromFileSharing()
        Defaults.pgpPublicKeyArmor = nil
        Defaults.pgpPrivateKeyArmor = nil
        Defaults.gitSSHPrivateKeyArmor = nil
    }

    // MARK: - Repository

    public var storeURL: URL {
        repository.storeURL
    }

    public var gitRepository: (any GitRepository)? {
        repository.gitRepository
    }

    /// `nil` when the configured name or email is not a valid git signature.
    public var gitSignatureForNow: GitSignature? {
        repository.signatureForNow
    }

    public var sizeOfRepositoryByteCount: UInt64 {
        repository.sizeInBytes
    }

    public var numberOfCommits: Int? {
        repository.numberOfCommits
    }

    public var numberOfLocalCommits: Int {
        (try? repository.localCommits()).map(\.count) ?? 0
    }

    public var lastSyncedTime: Date? {
        Defaults.lastSyncedTime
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

    public func getRecentCommits(count: Int) throws -> [GitCommit] {
        try repository.recentCommits(count: count)
    }

    public func getLatestUpdateInfo(path: String) -> String {
        guard let lastCommitDate = try? repository.lastCommitDate(path: path) else {
            return "Unknown".localize()
        }
        if Date().timeIntervalSince(lastCommitDate) <= 60 {
            return "JustNow".localize()
        }
        return Self.dateFormatter.string(from: lastCommitDate)
    }

    public func cloneRepository(
        remoteRepoURL: URL,
        branchName: String,
        options: GitCredentialOptions = GitCredentialOptions(),
        transferProgressBlock: @escaping TransferProgressHandler = { _, _ in },
        checkoutProgressBlock: @escaping CheckoutProgressHandler = { _ in }
    ) throws {
        secrets.gitPassword = nil
        secrets.gitSSHPrivateKeyPassphrase = nil
        do {
            try repository.clone(
                from: remoteRepoURL,
                branchName: branchName,
                options: options,
                transferProgressBlock: transferProgressBlock,
                checkoutProgressBlock: checkoutProgressBlock
            )
        } catch {
            Defaults.lastSyncedTime = nil
            DispatchQueue.main.async {
                self.index.deleteAll()
                self.notificationCenter.post(name: .passwordStoreUpdated, object: nil)
            }
            throw error
        }
        Defaults.lastSyncedTime = Date()
        DispatchQueue.main.async {
            self.index.rebuild(from: self.storeURL)
            self.notificationCenter.post(name: .passwordStoreUpdated, object: nil)
        }
    }

    public func pullRepository(
        options: GitCredentialOptions,
        progressBlock: @escaping TransferProgressHandler = { _, _ in }
    ) throws {
        try repository.pull(options: options, progressBlock: progressBlock)
        Defaults.lastSyncedTime = Date()
        index.setAllSynced()
        DispatchQueue.main.async {
            self.index.rebuild(from: self.storeURL)
            self.notificationCenter.post(name: .passwordStoreUpdated, object: nil)
        }
    }

    public func pushRepository(
        options: GitCredentialOptions,
        transferProgressBlock: @escaping PushProgressHandler = { _, _ in }
    ) throws {
        try repository.push(options: options, transferProgressBlock: transferProgressBlock)
    }

    /// Discards the local commits and returns how many there were.
    public func reset() throws -> Int {
        let localCommitsCount = try repository.reset()
        index.setAllSynced()
        index.rebuild(from: storeURL)

        notificationCenter.post(name: .passwordStoreUpdated, object: nil)
        notificationCenter.post(name: .passwordStoreChangeDiscarded, object: nil)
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

    public func setAllSynced() {
        index.setAllSynced()
    }

    // MARK: - Passwords

    public func add(password: Password, keyID: String? = nil) throws -> PasswordEntity? {
        let saveURL = password.fileURL(in: storeURL)
        try repository.createParentDirectories(of: saveURL)
        try crypto.encrypt(password: password, keyID: keyID).write(to: saveURL)
        try repository.add(path: password.path)
        try repository.commit(message: "AddPassword.".localize(password.path))
        let newPasswordEntity = try index.insert(password)
        notificationCenter.post(name: .passwordStoreUpdated, object: nil)
        return newPasswordEntity
    }

    public func delete(passwordEntity: PasswordEntity) throws {
        if !passwordEntity.children.isEmpty {
            throw AppError.cannotDeleteNonEmptyDirectory
        }

        let deletedFileURL = passwordEntity.fileURL(in: storeURL)
        let deletedFilePath = passwordEntity.path
        if !passwordEntity.isDir {
            try repository.rm(path: passwordEntity.path)
        }
        index.delete(passwordEntity)
        try repository.removeEmptyParentDirectories(of: deletedFileURL)
        try repository.commit(message: "RemovePassword.".localize(deletedFilePath))
        notificationCenter.post(name: .passwordStoreUpdated, object: nil)
    }

    public func edit(passwordEntity: PasswordEntity, password: Password, keyID: String? = nil) throws -> PasswordEntity? {
        guard !passwordEntity.isDir else {
            // caller should ensure this, so this is not a user-facing error
            throw AppError.other(message: "Cannot edit a directory")
        }

        var newPasswordEntity: PasswordEntity? = passwordEntity
        let url = passwordEntity.fileURL(in: storeURL)

        if password.changed & PasswordChange.content.rawValue != 0 {
            try crypto.encrypt(password: password, keyID: keyID).write(to: url)
            try repository.add(path: password.path)
            try repository.commit(message: "EditPassword.".localize(passwordEntity.path))
            index.markUnsynced(passwordEntity)
            newPasswordEntity = passwordEntity
        }

        if password.changed & PasswordChange.path.rawValue != 0 {
            try repository.createParentDirectories(of: password.fileURL(in: storeURL))
            newPasswordEntity = try index.insert(password)
            try repository.mv(from: passwordEntity.path, to: password.path)
            try repository.removeEmptyParentDirectories(of: url)
            let deletedFilePath = passwordEntity.path
            index.delete(passwordEntity)
            try repository.commit(message: "RenamePassword.".localize(deletedFilePath, password.path))
        }
        notificationCenter.post(name: .passwordStoreUpdated, object: nil)
        return newPasswordEntity
    }

    /// Safe to call from any context: entity attributes are read on the context's queue.
    public func decrypt(passwordEntity: PasswordEntity, passphraseProvider: PassphraseProvider, keyID: String? = nil) async throws -> Password {
        let (name, path) = await index.nameAndPath(of: passwordEntity)
        return try await crypto.decrypt(name: name, path: path, passphraseProvider: passphraseProvider, keyID: keyID)
    }

    /// Safe to call from any context, like `decrypt(passwordEntity:passphraseProvider:keyID:)`.
    public func decrypt(path: String, passphraseProvider: PassphraseProvider, keyID: String? = nil) async throws -> Password {
        let name = await index.name(path: path)
        guard let name else {
            throw AppError.decryption
        }
        return try await crypto.decrypt(name: name, path: path, passphraseProvider: passphraseProvider, keyID: keyID)
    }

    public func encrypt(password: Password, keyID: String? = nil) throws -> Data {
        try crypto.encrypt(password: password, keyID: keyID)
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
        Defaults.gitSSHKeySource = nil
        Defaults.gitSSHPrivateKeyArmor = nil
        Defaults.gitSSHPrivateKeyURL = nil
        secrets.removeGitSSHPrivateKey()
    }

    /// Deletes the working copy and the index.
    public func eraseStoreData() {
        repository.removeWorkingCopy()
        index.deleteAll()

        notificationCenter.post(name: .passwordStoreUpdated, object: nil)
        notificationCenter.post(name: .passwordStoreErased, object: nil)
    }

    /// Deletes the store, every secret and all settings.
    public func erase() {
        eraseStoreData()
        secrets.removeAll()
        Defaults.removeAll()

        PasscodeLock.shared.delete()
        PGPAgent.shared.uninitKeys()
    }
}
