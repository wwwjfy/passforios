//
//  RepositoryService.swift
//  PassServices
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation
import PassCore
import PassGit
import PassStorage

/// The git working copy of the password store at `storeURL`.
public final class RepositoryService {
    public let storeURL: URL

    private let settings: Settings
    private let fileManager = FileManager.default
    private let lock = NSLock()
    private var repository: (any GitRepository)?

    /// Opens the repository at `storeURL` if there is one.
    public init(storeURL: URL, settings: Settings) {
        self.storeURL = storeURL
        self.settings = settings
        guard fileManager.fileExists(atPath: storeURL.path) else {
            return
        }
        do {
            self.repository = try GitBackend.openRepository(at: storeURL)
        } catch {
            print(error)
        }
    }

    public var gitRepository: (any GitRepository)? {
        lock.withLock { repository }
    }

    public var exists: Bool {
        fileManager.fileExists(atPath: storeURL.path)
    }

    /// `nil` when the configured name or email is not a valid git signature.
    public var signatureForNow: GitSignature? {
        let signature = GitSignature(
            name: settings.gitSignatureName ?? Globals.gitSignatureDefaultName,
            email: settings.gitSignatureEmail ?? Globals.gitSignatureDefaultEmail
        )
        return signature.isValid ? signature : nil
    }

    public var sizeInBytes: UInt64 {
        (try? fileManager.allocatedSizeOfDirectoryAtURL(directoryURL: storeURL)) ?? 0
    }

    public var numberOfCommits: Int? {
        gitRepository?.numberOfCommits()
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
        lock.withLock { repository = cloned }
    }

    public func pull(options: GitCredentialOptions, progressBlock: @escaping TransferProgressHandler) throws {
        try openRepository().pull(options: options, transferProgressBlock: progressBlock)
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

    func add(path: String) throws {
        try openRepository().add(path: path)
    }

    func rm(path: String) throws {
        try openRepository().rm(path: path)
    }

    func mv(from: String, to: String) throws {
        try openRepository().mv(from: from, to: to)
    }

    @discardableResult
    func commit(message: String) throws -> GitCommit {
        guard let repository = gitRepository, let signature = signatureForNow else {
            throw AppError.repositoryNotSet
        }
        return try repository.commit(signature: signature, message: message)
    }

    /// Deletes the working copy and closes the repository.
    func removeWorkingCopy() {
        try? fileManager.removeItem(at: storeURL)
        lock.withLock { repository = nil }
    }

    func createParentDirectories(of url: URL) throws {
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    /// Deletes the directories above `url` that are empty, from the innermost up.
    func removeEmptyParentDirectories(of url: URL) throws {
        var directory = url.deletingLastPathComponent()
        while try fileManager.contentsOfDirectory(atPath: directory.path).isEmpty {
            try fileManager.removeItem(at: directory)
            directory.deleteLastPathComponent()
        }
    }

    private func openRepository() throws -> any GitRepository {
        guard let repository = gitRepository else {
            throw AppError.repositoryNotSet
        }
        return repository
    }
}
