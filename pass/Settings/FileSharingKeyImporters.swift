//
//  FileSharingKeyImporters.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassServices
import PassStorage

/// Imports the SSH private key copied to the app with iTunes/Finder file sharing.
struct FileSharingSSHKeyImporter: SSHKeyImporter {
    static let keySource = KeySource.itunes
    static let label = "ITunesFileSharing".localize()

    let environment: AppEnvironment

    func isReadyToUse() -> Bool {
        environment.keyFileManager(for: SSHKey.PRIVATE).doesKeyFileExist()
    }

    func importKeys() throws {
        try environment.keyFileManager(for: SSHKey.PRIVATE).importKeyFromFileSharing()
    }
}
