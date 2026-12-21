//
//  RepositoryService.swift
//  PassServices
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation
import os
import PassCore
import PassGit
import PassStorage

/// The git working copy of the password store at `storeURL`. Git operations run one at a time on a queue of their own,
/// since remote ones block their thread for as long as the network takes.
public actor RepositoryService {
    public nonisolated let storeURL: URL

    private nonisolated let settings: Settings
    private nonisolated let queue = DispatchSerialQueue(label: "RepositoryService", qos: .userInitiated)
    /// Only used for git operations on `queue`; the lock allows closing it while one is running.
    private nonisolated let repository: OSAllocatedUnfairLock<(any GitRepository)?>

    private nonisolated var fileManager: FileManager {
        .default
    }

    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    /// Opens the repository at `storeURL` if there is one.
    public init(storeURL: URL, settings: Settings) {
        self.storeURL = storeURL
        self.settings = settings
        var repository: (any GitRepository)?
        if FileManager.default.fileExists(atPath: storeURL.path) {
            do {
                repository = try GitBackend.openRepository(at: storeURL)
            } catch {
                print(error)
            }
        }
        self.repository = OSAllocatedUnfairLock(uncheckedState: repository)
    }

    /// Whether there is a working copy that could be opened as a git repository.
    public nonisolated var isOpen: Bool {
        repository.withLockUnchecked { $0 != nil }
    }

    public nonisolated var exists: Bool {
        fileManager.fileExists(atPath: storeURL.path)
    }

    /// `nil` when the configured name or email is not a valid git signature.
    public nonisolated var signatureForNow: GitSignature? {
        let signature = GitSignature(
            name: settings.gitSignatureName ?? defaultSignature.name,
            email: settings.gitSignatureEmail ?? defaultSignature.email
        )
        return signature.isValid ? signature : nil
    }

    private nonisolated var defaultSignature: GitSignature {
        GitSignature(name: Globals.gitSignatureDefaultName, email: Globals.gitSignatureDefaultEmail)
    }

    public nonisolated var sizeInBytes: UInt64 {
        (try? fileManager.allocatedSizeOfDirectoryAtURL(directoryURL: storeURL)) ?? 0
    }

    public var numberOfCommits: Int? {
        try? openRepository().numberOfCommits()
    }

    public func localCommits() throws -> [GitCommit] {
        try openRepository().getLocalCommits()
    }

    public func recentCommits(count: Int) throws -> [GitCommit] {
        try openRepository().getRecentCommits(count: count)
    }

    public func lastCommitDate(path: String) throws -> Date {
        try openRepository().lastCommitDate(path: path)
    }

    /// Replaces the working copy with a clone of `remoteURL`. If the clone fails, the working copy is gone.
    public func clone(
        from remoteURL: URL,
        branchName: String,
        options: GitCredentialOptions,
        transferProgressBlock: @escaping TransferProgressHandler,
        checkoutProgressBlock: @escaping CheckoutProgressHandler
    ) throws {
        removeWorkingCopy()
        let cloned = try GitBackend.cloneRepository(
            from: remoteURL,
            to: storeURL,
            branchName: branchName,
            options: options,
            transferProgressBlock: transferProgressBlock,
            checkoutProgressBlock: checkoutProgressBlock
        )
        repository.withLockUnchecked { $0 = cloned }
    }

    public func pull(options: GitCredentialOptions, progressBlock: @escaping TransferProgressHandler) throws {
        try openRepository().pull(options: options, signature: signatureForNow ?? defaultSignature, transferProgressBlock: progressBlock)
    }

    public func push(options: GitCredentialOptions, transferProgressBlock: @escaping PushProgressHandler) throws {
        try openRepository().push(options: options, transferProgressBlock: transferProgressBlock)
    }

    /// Discards the local commits and returns how many there were.
    public func reset() throws -> Int {
        let repository = try openRepository()
        let localCommitsCount = try repository.getLocalCommits().count
        try repository.reset()
        return localCommitsCount
    }

    /// Writes `data` to the file at `path`, creating the directories above it, and commits it.
    func save(_ data: Data, at path: String, message: String) throws {
        let (repository, signature) = try prepareCommit()
        let url = storeURL.appendingPathComponent(path)
        try createParentDirectories(of: url)
        try data.write(to: url)
        try repository.add(path: path)
        _ = try repository.commit(signature: signature, message: message)
    }

    /// Moves a file, deletes the directories this leaves empty and commits.
    func move(from: String, to: String, message: String) throws {
        let (repository, signature) = try prepareCommit()
        try createParentDirectories(of: storeURL.appendingPathComponent(to))
        try repository.mv(from: from, to: to)
        try removeEmptyParentDirectories(of: storeURL.appendingPathComponent(from))
        _ = try repository.commit(signature: signature, message: message)
    }

    /// Deletes a file, or nothing for a directory without tracked passwords, then the directories above that are empty,
    /// and commits.
    func delete(path: String, isDirectory: Bool, message: String) throws {
        let (repository, signature) = try prepareCommit()
        if !isDirectory {
            try repository.rm(path: path)
        }
        try removeEmptyParentDirectories(of: storeURL.appendingPathComponent(path))
        _ = try repository.commit(signature: signature, message: message)
    }

    /// Deletes the working copy and closes the repository, without waiting for a running operation.
    nonisolated func removeWorkingCopy() {
        try? fileManager.removeItem(at: storeURL)
        repository.withLockUnchecked { $0 = nil }
    }

    private func createParentDirectories(of url: URL) throws {
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    /// Deletes the directories above `url` that are empty, from the innermost up.
    private func removeEmptyParentDirectories(of url: URL) throws {
        var directory = url.deletingLastPathComponent()
        while try fileManager.contentsOfDirectory(atPath: directory.path).isEmpty {
            try fileManager.removeItem(at: directory)
            directory.deleteLastPathComponent()
        }
    }

    private func openRepository() throws -> any GitRepository {
        guard let repository = repository.withLockUnchecked({ $0 }) else {
            throw AppError.repositoryNotSet
        }
        return repository
    }

    /// Checks everything a commit needs, so that the working copy is not touched when it cannot be committed.
    private func prepareCommit() throws -> (any GitRepository, GitSignature) {
        guard let signature = signatureForNow else {
            throw AppError.repositoryNotSet
        }
        return try (openRepository(), signature)
    }
}
