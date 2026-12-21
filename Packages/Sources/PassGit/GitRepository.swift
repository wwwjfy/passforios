//
//  GitRepository.swift
//  PassGit
//
//  Created by Mingshen Sun on 1/25/25.
//  Copyright © 2025 Bob Sun. All rights reserved.
//

import Foundation

/// A local clone of the password store repository. Implementations hide the git backend.
public protocol GitRepository: AnyObject {
    func checkoutAndChangeBranch(branchName: String, progressBlock: @escaping CheckoutProgressHandler) throws
    /// Fetches and merges the remote branch. `signature` is for the merge commit, if there has to be one. On conflicts, the
    /// error lists the files and nothing is changed.
    func pull(options: GitCredentialOptions, signature: GitSignature, transferProgressBlock: @escaping TransferProgressHandler) throws
    func push(options: GitCredentialOptions, transferProgressBlock: @escaping PushProgressHandler) throws

    func add(path: String) throws
    func rm(path: String) throws
    func mv(from: String, to: String) throws
    func commit(signature: GitSignature, message: String) throws -> GitCommit
    /// Discards the commits not yet pushed to the remote branch.
    func reset() throws

    /// Up to `count` commits, newest first, starting at HEAD.
    func getRecentCommits(count: Int) throws -> [GitCommit]
    /// Commits on the current branch that are not on its remote branch, newest first.
    func getLocalCommits() throws -> [GitCommit]
    func numberOfCommits() -> Int
    func lastCommitDate(path: String) throws -> Date
}

public extension GitRepository {
    func commit(name: String, email: String, message: String) throws -> GitCommit {
        try commit(signature: GitSignature(name: name, email: email), message: message)
    }
}
