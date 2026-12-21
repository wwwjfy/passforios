//
//  GitBackend.swift
//  PassGit
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation

/// Opens, clones and creates repositories with the git backend in use, so callers only see `GitRepository`.
public enum GitBackend {
    /// Opens the existing repository at `localDir`.
    public static func openRepository(at localDir: URL) throws -> any GitRepository {
        try ObjectiveGitRepository(with: localDir)
    }

    /// Clones `remoteURL` into `workingDir` and checks out `branchName`.
    public static func cloneRepository( // swiftlint:disable:this function_parameter_count
        from remoteURL: URL,
        to workingDir: URL,
        branchName: String,
        options: GitCredentialOptions,
        transferProgressBlock: @escaping TransferProgressHandler,
        checkoutProgressBlock: @escaping CheckoutProgressHandler
    ) throws -> any GitRepository {
        try ObjectiveGitRepository(
            from: remoteURL,
            to: workingDir,
            branchName: branchName,
            options: options,
            transferProgressBlock: transferProgressBlock,
            checkoutProgressBlock: checkoutProgressBlock
        )
    }

    /// Creates an empty non-bare repository at `url`.
    public static func initializeEmptyRepository(at url: URL) throws {
        try ObjectiveGitRepository.initializeEmpty(at: url)
    }
}
