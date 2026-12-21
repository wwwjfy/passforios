//
//  Globals.swift
//  PassStorage
//
//  Created by Mingshen Sun on 21/1/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import CoreData
import Foundation
import PassCore

/// Identifiers, paths and keychain keys shared by the app and its extensions. Changing a value breaks existing installs.
public final class Globals {
    public static let bundleIdentifier = "net.wwwjfy.passforios"

    public static let groupIdentifier = "group." + bundleIdentifier

    private static let appGroupContainerURL = UITestMode.isEnabled
        ? UITestMode.containerURL
        : FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier)
    public static let isSharedContainerAvailable = appGroupContainerURL != nil
    /// Falls back to a temporary directory when the app group is unavailable; check `startupError` before using it.
    public static let sharedContainerURL = resolveSharedContainerURL(appGroupContainerURL)
    public static let documentPath = sharedContainerURL.appendingPathComponent("Documents").path
    public static let libraryPath = sharedContainerURL.appendingPathComponent("Library").path
    public static let pgpPublicKeyPath = documentPath + "/gpg_key.pub"
    public static let pgpPrivateKeyPath = documentPath + "/gpg_key"
    public static let gitSSHPrivateKeyPath = documentPath + "/ssh_key"
    public static let repositoryURL = sharedContainerURL.appendingPathComponent("Library/password-store/")

    public static let dbPath = documentPath + "/pass.sqlite"
    public static let dbURL = URL(fileURLWithPath: dbPath)

    public static let iTunesFileSharingPath = UITestMode.isEnabled
        ? UITestMode.containerURL.appendingPathComponent("FileSharing").path
        : NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true)[0]
    public static let iTunesFileSharingPGPPublic = iTunesFileSharingPath + "/gpg_key.pub"
    public static let iTunesFileSharingPGPPrivate = iTunesFileSharingPath + "/gpg_key"
    public static let iTunesFileSharingSSHPrivate = iTunesFileSharingPath + "/ssh_key"

    public static let gitPassword = "gitPassword"
    public static let gitSSHPrivateKeyPassphrase = "gitSSHPrivateKeyPassphrase"
    public static let pgpKeyPassphrase = "pgpKeyPassphrase"

    public static let gitSignatureDefaultName = "Pass for iOS"
    public static let gitSignatureDefaultEmail = "user@passforios"

    /// Non-nil when the app or extension cannot work: show it instead of the password UI and do not touch the store.
    public static var startupError: AppError? {
        startupError(isSharedContainerAvailable: isSharedContainerAvailable, model: NSManagedObjectModel.sharedModel)
    }

    static func resolveSharedContainerURL(_ appGroupContainerURL: URL?) -> URL {
        appGroupContainerURL ?? FileManager.default.temporaryDirectory.appendingPathComponent(groupIdentifier, isDirectory: true)
    }

    static func startupError(isSharedContainerAvailable: Bool, model: NSManagedObjectModel?) -> AppError? {
        if !isSharedContainerAvailable {
            return .sharedContainerUnavailable
        }
        if model == nil {
            return .dataModelUnavailable
        }
        return nil
    }

    private init() {}
}
