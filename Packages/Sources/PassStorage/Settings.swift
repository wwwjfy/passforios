//
//  Settings.swift
//  PassStorage
//

import Foundation
import PassCore

public enum KeySource: String, Sendable {
    case url, armor, file, itunes
}

public enum GitAuthenticationMethod: String, Sendable {
    case password, key
}

/// User preferences and app state persisted between launches and shared with the extensions.
/// Setting an optional value to `nil` removes it.
public protocol Settings: AnyObject, Sendable {
    var pgpKeySource: KeySource? { get set }
    var pgpPublicKeyURL: URL? { get set }
    var pgpPrivateKeyURL: URL? { get set }
    var isYubiKeyEnabled: Bool { get set }

    // Legacy values, only read to migrate or removed.
    var pgpPublicKeyArmor: String? { get set }
    var pgpPrivateKeyArmor: String? { get set }
    var gitSSHPrivateKeyArmor: String? { get set }
    var passcodeKey: String? { get set }

    var gitURL: URL { get set }
    var gitAuthenticationMethod: GitAuthenticationMethod { get set }
    var gitUsername: String { get set }
    var gitBranchName: String { get set }
    var gitSSHPrivateKeyURL: URL? { get set }
    var gitSSHKeySource: KeySource? { get set }
    var gitSignatureName: String? { get set }
    var gitSignatureEmail: String? { get set }

    var lastSyncedTime: Date? { get set }
    /// The last data migration applied, see `Migrations`.
    var migrationVersion: Int { get set }

    var isHideUnknownOn: Bool { get set }
    var isHideOTPOn: Bool { get set }
    var isRememberPGPPassphraseOn: Bool { get set }
    var isRememberGitCredentialPassphraseOn: Bool { get set }
    var isEnableGPGIDOn: Bool { get set }
    var isShowFolderOn: Bool { get set }
    var isHidePasswordImagesOn: Bool { get set }
    var searchDefault: SearchBarScope? { get set }
    var passwordGenerator: PasswordGenerator { get set }

    var encryptInArmored: Bool { get set }

    var autoCopyOTP: Bool { get set }

    func removeAll()
}
