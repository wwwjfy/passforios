//
//  InMemorySettings.swift
//  passKitTests
//

import Foundation
@testable import passKit

/// Defaults must match `UserDefaultsSettings` on an empty suite (checked by `SettingsTest`).
final class InMemorySettings: Settings {
    var pgpKeySource: KeySource?
    var pgpPublicKeyURL: URL?
    var pgpPrivateKeyURL: URL?
    var isYubiKeyEnabled = false

    var pgpPublicKeyArmor: String?
    var pgpPrivateKeyArmor: String?
    var gitSSHPrivateKeyArmor: String?
    var passcodeKey: String?

    var gitURL = URL(string: "https://")!
    var gitAuthenticationMethod = GitAuthenticationMethod.password
    var gitUsername = "git"
    var gitBranchName = "master"
    var gitSSHPrivateKeyURL: URL?
    var gitSSHKeySource: KeySource?
    var gitSignatureName: String?
    var gitSignatureEmail: String?

    var lastSyncedTime: Date?
    var migrationVersion = 0

    var isHideUnknownOn = false
    var isHideOTPOn = false
    var isRememberPGPPassphraseOn = false
    var isRememberGitCredentialPassphraseOn = false
    var isEnableGPGIDOn = false
    var isShowFolderOn = true
    var isHidePasswordImagesOn = false
    var searchDefault: SearchBarScope? = .all
    var passwordGenerator = PasswordGenerator()

    var encryptInArmored = false

    var autoCopyOTP = false

    func removeAll() {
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
