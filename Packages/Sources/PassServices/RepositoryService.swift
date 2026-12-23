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

/// The file to replace is not the expected one anymore, for example because a pull changed or deleted it; nothing was written.
public struct FileChangedError: Error {}

/// The git working copy of the password store at `storeURL`. Git operations run one at a time on a queue of their own,
/// since remote ones block their thread for as long as the network takes.
public actor RepositoryService {
    public nonisolated let storeURL: URL

    private nonisolated let settings: Settings
    /// `FileManager.default` is thread-safe; other managers are only injected by tests.
    private nonisolated(unsafe) let fileManager: FileManager
    private nonisolated let queue = DispatchSerialQueue(label: "RepositoryService", qos: .userInitiated)
    /// The repository is only used for git operations on `queue`; the lock allows closing it while one is running.
    private nonisolated let workingCopy: OSAllocatedUnfairLock<WorkingCopy>

    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    /// Opens the repository at `storeURL` if there is one.
    public init(storeURL: URL, settings: Settings) {
        self.init(storeURL: storeURL, settings: settings, fileManager: .default)
    }

    init(storeURL: URL, settings: Settings, fileManager: FileManager) {
        self.storeURL = storeURL
        self.settings = settings
        self.fileManager = fileManager
        var repository: (any GitRepository)?
        if fileManager.fileExists(atPath: storeURL.path) {
            do {
                repository = try GitBackend.openRepository(at: storeURL)
            } catch {
                print(error)
            }
        }
        self.workingCopy = OSAllocatedUnfairLock(uncheckedState: WorkingCopy(repository: repository))
    }

    /// Whether there is a working copy that could be opened as a git repository.
    public nonisolated var isOpen: Bool {
        workingCopy.withLockUnchecked { $0.repository != nil }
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

    /// Replaces the working copy with a clone of `remoteURL`. If the clone fails, or the working copy is removed while it
    /// runs, the working copy is gone.
    public func clone(
        from remoteURL: URL,
        branchName: String,
        options: GitCredentialOptions,
        transferProgressBlock: @escaping TransferProgressHandler,
        checkoutProgressBlock: @escaping CheckoutProgressHandler
    ) throws {
        removeWorkingCopy()
        let removals = workingCopy.withLockUnchecked(\.removals)
        let cloned = try droppingResultIfRemoved(since: removals) {
            try GitBackend.cloneRepository(
                from: remoteURL,
                to: storeURL,
                branchName: branchName,
                options: options,
                transferProgressBlock: transferProgressBlock,
                checkoutProgressBlock: checkoutProgressBlock
            )
        }
        let isKept = workingCopy.withLockUnchecked { workingCopy in
            guard workingCopy.removals == removals else {
                return false
            }
            workingCopy.repository = cloned
            return true
        }
        guard isKept else {
            try? fileManager.removeItem(at: storeURL)
            throw AppError.repositoryNotSet
        }
    }

    /// Throws `AppError.repositoryNotSet` if the working copy is removed while the pull runs.
    public func pull(options: GitCredentialOptions, progressBlock: @escaping TransferProgressHandler) throws {
        let (repository, removals) = try openRepositoryAndRemovals()
        try droppingResultIfRemoved(since: removals) {
            try repository.pull(options: options, signature: signatureForNow ?? defaultSignature, transferProgressBlock: progressBlock)
        }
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

    /// Writes `data` to the file at `path`, creating the directories above it, and commits it. With an `expectedFile`,
    /// throws `FileChangedError` instead if the file has other contents once the operations before this one are done.
    func save(_ data: Data, at path: String, message: String, replacing expectedFile: Data? = nil) throws {
        let (repository, signature) = try prepareCommit()
        let url = storeURL.appendingPathComponent(path)
        if let expectedFile, (try? Data(contentsOf: url)) != expectedFile {
            throw FileChangedError()
        }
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

    /// Closes the repository and deletes the working copy, without waiting for a running operation. A running clone or
    /// pull then deletes what it wrote and throws. The removal is counted before the files go, so that an operation
    /// finishing in between cannot keep its result.
    nonisolated func removeWorkingCopy() {
        workingCopy.withLockUnchecked { workingCopy in
            workingCopy.repository = nil
            workingCopy.removals += 1
        }
        try? fileManager.removeItem(at: storeURL)
    }

    /// Runs `operation`; if the working copy was removed since `removals` was read, deletes what the operation wrote into
    /// `storeURL` and throws `AppError.repositoryNotSet` instead of returning or rethrowing.
    private func droppingResultIfRemoved<T>(since removals: Int, _ operation: () throws -> T) throws -> T {
        let result = Result(catching: operation)
        guard workingCopy.withLockUnchecked(\.removals) == removals else {
            try? fileManager.removeItem(at: storeURL)
            throw AppError.repositoryNotSet
        }
        return try result.get()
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
        try openRepositoryAndRemovals().repository
    }

    private func openRepositoryAndRemovals() throws -> (repository: any GitRepository, removals: Int) {
        let (repository, removals) = workingCopy.withLockUnchecked { ($0.repository, $0.removals) }
        guard let repository else {
            throw AppError.repositoryNotSet
        }
        return (repository, removals)
    }

    /// Checks everything a commit needs, so that the working copy is not touched when it cannot be committed.
    private func prepareCommit() throws -> (any GitRepository, GitSignature) {
        guard let signature = signatureForNow else {
            throw AppError.repositoryNotSet
        }
        return try (openRepository(), signature)
    }
}

private struct WorkingCopy {
    var repository: (any GitRepository)?
    /// How often the working copy was removed.
    var removals = 0
}
