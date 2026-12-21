//
//  InMemorySettings.swift
//  PassStorage
//

import Foundation
import PassCore

/// `Settings` kept in memory, for tests. Defaults must match `UserDefaultsSettings` on an empty suite
/// (checked by `SettingsTest`).
public final class InMemorySettings: Settings {
    public var pgpKeySource: KeySource?
    public var pgpPublicKeyURL: URL?
    public var pgpPrivateKeyURL: URL?
    public var isYubiKeyEnabled = false

    public var pgpPublicKeyArmor: String?
    public var pgpPrivateKeyArmor: String?
    public var gitSSHPrivateKeyArmor: String?
    public var passcodeKey: String?

    public var gitURL = URL(string: "https://")!
    public var gitAuthenticationMethod = GitAuthenticationMethod.password
    public var gitUsername = "git"
    public var gitBranchName = "master"
    public var gitSSHPrivateKeyURL: URL?
    public var gitSSHKeySource: KeySource?
    public var gitSignatureName: String?
    public var gitSignatureEmail: String?

    public var lastSyncedTime: Date?
    public var migrationVersion = 0

    public var isHideUnknownOn = false
    public var isHideOTPOn = false
    public var isRememberPGPPassphraseOn = false
    public var isRememberGitCredentialPassphraseOn = false
    public var isEnableGPGIDOn = false
    public var isShowFolderOn = true
    public var isHidePasswordImagesOn = false
    public var searchDefault: SearchBarScope? = .all
    public var passwordGenerator = PasswordGenerator()

    public var encryptInArmored = false

    public var autoCopyOTP = false

    public init() {}

    public func removeAll() {
        let empty = InMemorySettings()
        pgpKeySource = empty.pgpKeySource
        pgpPublicKeyURL = empty.pgpPublicKeyURL
        pgpPrivateKeyURL = empty.pgpPrivateKeyURL
        isYubiKeyEnabled = empty.isYubiKeyEnabled
        pgpPublicKeyArmor = empty.pgpPublicKeyArmor
        pgpPrivateKeyArmor = empty.pgpPrivateKeyArmor
        gitSSHPrivateKeyArmor = empty.gitSSHPrivateKeyArmor
        passcodeKey = empty.passcodeKey
        gitURL = empty.gitURL
        gitAuthenticationMethod = empty.gitAuthenticationMethod
        gitUsername = empty.gitUsername
        gitBranchName = empty.gitBranchName
        gitSSHPrivateKeyURL = empty.gitSSHPrivateKeyURL
        gitSSHKeySource = empty.gitSSHKeySource
        gitSignatureName = empty.gitSignatureName
        gitSignatureEmail = empty.gitSignatureEmail
        lastSyncedTime = empty.lastSyncedTime
        migrationVersion = empty.migrationVersion
        isHideUnknownOn = empty.isHideUnknownOn
        isHideOTPOn = empty.isHideOTPOn
        isRememberPGPPassphraseOn = empty.isRememberPGPPassphraseOn
        isRememberGitCredentialPassphraseOn = empty.isRememberGitCredentialPassphraseOn
        isEnableGPGIDOn = empty.isEnableGPGIDOn
        isShowFolderOn = empty.isShowFolderOn
        isHidePasswordImagesOn = empty.isHidePasswordImagesOn
        searchDefault = empty.searchDefault
        passwordGenerator = empty.passwordGenerator
        encryptInArmored = empty.encryptInArmored
        autoCopyOTP = empty.autoCopyOTP
    }
}
