//
//  DefaultsKeys.swift
//  PassStorage
//
//  Created by Mingshen Sun on 21/1/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import Foundation
import PassCore
import SwiftyUserDefaults

// Workaround for Xcode 13: https://github.com/sunshinejr/SwiftyUserDefaults/issues/285

public extension DefaultsSerializable where Self: Codable {
    typealias Bridge = DefaultsCodableBridge<Self>
    typealias ArrayBridge = DefaultsCodableBridge<[Self]>
}

public extension DefaultsSerializable where Self: RawRepresentable {
    typealias Bridge = DefaultsRawRepresentableBridge<Self>
    typealias ArrayBridge = DefaultsRawRepresentableArrayBridge<[Self]>
}

public let Defaults: Settings = UserDefaultsSettings(
    defaults: UserDefaults(suiteName: UITestMode.isEnabled ? UITestMode.defaultsSuiteName : Globals.groupIdentifier)!
)

extension KeySource: DefaultsSerializable {}
extension GitAuthenticationMethod: DefaultsSerializable {}
extension SearchBarScope: DefaultsSerializable {}
extension PasswordGenerator: DefaultsSerializable {}

extension DefaultsKeys {
    var pgpKeySource: DefaultsKey<KeySource?> { DefaultsKey("pgpKeySource") }
    var pgpPublicKeyURL: DefaultsKey<URL?> { DefaultsKey("pgpPublicKeyURL") }
    var pgpPrivateKeyURL: DefaultsKey<URL?> { DefaultsKey("pgpPrivateKeyURL") }
    var isYubiKeyEnabled: DefaultsKey<Bool> { DefaultsKey("isYubiKeyEnabled", defaultValue: false) }

    // Keep them for legacy reasons.
    var pgpPublicKeyArmor: DefaultsKey<String?> { DefaultsKey("pgpPublicKeyArmor") }
    var pgpPrivateKeyArmor: DefaultsKey<String?> { DefaultsKey("pgpPrivateKeyArmor") }
    var gitSSHPrivateKeyArmor: DefaultsKey<String?> { DefaultsKey("gitSSHPrivateKeyArmor") }
    var passcodeKey: DefaultsKey<String?> { DefaultsKey("passcodeKey") }

    var gitURL: DefaultsKey<URL> { DefaultsKey("gitURL", defaultValue: URL(string: "https://")!) }
    var gitAuthenticationMethod: DefaultsKey<GitAuthenticationMethod> { DefaultsKey("gitAuthenticationMethod", defaultValue: GitAuthenticationMethod.password) }
    var gitUsername: DefaultsKey<String> { DefaultsKey("gitUsername", defaultValue: "git") }
    var gitBranchName: DefaultsKey<String> { DefaultsKey("gitBranchName", defaultValue: "master") }
    var gitSSHPrivateKeyURL: DefaultsKey<URL?> { DefaultsKey("gitSSHPrivateKeyURL") }
    var gitSSHKeySource: DefaultsKey<KeySource?> { DefaultsKey("gitSSHKeySource") }
    var gitSignatureName: DefaultsKey<String?> { DefaultsKey("gitSignatureName") }
    var gitSignatureEmail: DefaultsKey<String?> { DefaultsKey("gitSignatureEmail") }

    var lastSyncedTime: DefaultsKey<Date?> { DefaultsKey("lastSyncedTime") }
    var migrationVersion: DefaultsKey<Int> { DefaultsKey("migrationVersion", defaultValue: 0) }

    var isHideUnknownOn: DefaultsKey<Bool> { DefaultsKey("isHideUnknownOn", defaultValue: false) }
    var isHideOTPOn: DefaultsKey<Bool> { DefaultsKey("isHideOTPOn", defaultValue: false) }
    var isRememberPGPPassphraseOn: DefaultsKey<Bool> { DefaultsKey("isRememberPGPPassphraseOn", defaultValue: false) }
    var isRememberGitCredentialPassphraseOn: DefaultsKey<Bool> { DefaultsKey("isRememberGitCredentialPassphraseOn", defaultValue: false) }
    var isEnableGPGIDOn: DefaultsKey<Bool> { DefaultsKey("isEnableGPGIDOn", defaultValue: false) }
    var isShowFolderOn: DefaultsKey<Bool> { DefaultsKey("isShowFolderOn", defaultValue: true) }
    var isHidePasswordImagesOn: DefaultsKey<Bool> { DefaultsKey("isHidePasswordImagesOn", defaultValue: false) }
    var searchDefault: DefaultsKey<SearchBarScope?> { DefaultsKey("searchDefault", defaultValue: .all) }
    var passwordGenerator: DefaultsKey<PasswordGenerator> { DefaultsKey("passwordGenerator", defaultValue: PasswordGenerator()) }

    var encryptInArmored: DefaultsKey<Bool> { DefaultsKey("encryptInArmored", defaultValue: false) }

    var autoCopyOTP: DefaultsKey<Bool> { DefaultsKey("autoCopyOTP", defaultValue: false) }
}

/// `Settings` stored in a `UserDefaults` suite through SwiftyUserDefaults.
public final class UserDefaultsSettings: Settings {
    /// Only refers to the `UserDefaults`, which can be used from any thread.
    private nonisolated(unsafe) let adapter: DefaultsAdapter<DefaultsKeys>

    public init(defaults: UserDefaults) {
        self.adapter = DefaultsAdapter(defaults: defaults, keyStore: DefaultsKeys())
    }

    public var pgpKeySource: KeySource? {
        get { adapter.pgpKeySource }
        set { adapter.pgpKeySource = newValue }
    }

    public var pgpPublicKeyURL: URL? {
        get { adapter.pgpPublicKeyURL }
        set { adapter.pgpPublicKeyURL = newValue }
    }

    public var pgpPrivateKeyURL: URL? {
        get { adapter.pgpPrivateKeyURL }
        set { adapter.pgpPrivateKeyURL = newValue }
    }

    public var isYubiKeyEnabled: Bool {
        get { adapter.isYubiKeyEnabled }
        set { adapter.isYubiKeyEnabled = newValue }
    }

    public var pgpPublicKeyArmor: String? {
        get { adapter.pgpPublicKeyArmor }
        set { adapter.pgpPublicKeyArmor = newValue }
    }

    public var pgpPrivateKeyArmor: String? {
        get { adapter.pgpPrivateKeyArmor }
        set { adapter.pgpPrivateKeyArmor = newValue }
    }

    public var gitSSHPrivateKeyArmor: String? {
        get { adapter.gitSSHPrivateKeyArmor }
        set { adapter.gitSSHPrivateKeyArmor = newValue }
    }

    public var passcodeKey: String? {
        get { adapter.passcodeKey }
        set { adapter.passcodeKey = newValue }
    }

    public var gitURL: URL {
        get { adapter.gitURL }
        set { adapter.gitURL = newValue }
    }

    public var gitAuthenticationMethod: GitAuthenticationMethod {
        get { adapter.gitAuthenticationMethod }
        set { adapter.gitAuthenticationMethod = newValue }
    }

    public var gitUsername: String {
        get { adapter.gitUsername }
        set { adapter.gitUsername = newValue }
    }

    public var gitBranchName: String {
        get { adapter.gitBranchName }
        set { adapter.gitBranchName = newValue }
    }

    public var gitSSHPrivateKeyURL: URL? {
        get { adapter.gitSSHPrivateKeyURL }
        set { adapter.gitSSHPrivateKeyURL = newValue }
    }

    public var gitSSHKeySource: KeySource? {
        get { adapter.gitSSHKeySource }
        set { adapter.gitSSHKeySource = newValue }
    }

    public var gitSignatureName: String? {
        get { adapter.gitSignatureName }
        set { adapter.gitSignatureName = newValue }
    }

    public var gitSignatureEmail: String? {
        get { adapter.gitSignatureEmail }
        set { adapter.gitSignatureEmail = newValue }
    }

    public var lastSyncedTime: Date? {
        get { adapter.lastSyncedTime }
        set { adapter.lastSyncedTime = newValue }
    }

    public var migrationVersion: Int {
        get { adapter.migrationVersion }
        set { adapter.migrationVersion = newValue }
    }

    public var isHideUnknownOn: Bool {
        get { adapter.isHideUnknownOn }
        set { adapter.isHideUnknownOn = newValue }
    }

    public var isHideOTPOn: Bool {
        get { adapter.isHideOTPOn }
        set { adapter.isHideOTPOn = newValue }
    }

    public var isRememberPGPPassphraseOn: Bool {
        get { adapter.isRememberPGPPassphraseOn }
        set { adapter.isRememberPGPPassphraseOn = newValue }
    }

    public var isRememberGitCredentialPassphraseOn: Bool {
        get { adapter.isRememberGitCredentialPassphraseOn }
        set { adapter.isRememberGitCredentialPassphraseOn = newValue }
    }

    public var isEnableGPGIDOn: Bool {
        get { adapter.isEnableGPGIDOn }
        set { adapter.isEnableGPGIDOn = newValue }
    }

    public var isShowFolderOn: Bool {
        get { adapter.isShowFolderOn }
        set { adapter.isShowFolderOn = newValue }
    }

    public var isHidePasswordImagesOn: Bool {
        get { adapter.isHidePasswordImagesOn }
        set { adapter.isHidePasswordImagesOn = newValue }
    }

    public var searchDefault: SearchBarScope? {
        get { adapter.searchDefault }
        set { adapter.searchDefault = newValue }
    }

    public var passwordGenerator: PasswordGenerator {
        get { adapter.passwordGenerator }
        set { adapter.passwordGenerator = newValue }
    }

    public var encryptInArmored: Bool {
        get { adapter.encryptInArmored }
        set { adapter.encryptInArmored = newValue }
    }

    public var autoCopyOTP: Bool {
        get { adapter.autoCopyOTP }
        set { adapter.autoCopyOTP = newValue }
    }

    public func removeAll() {
        adapter.removeAll()
    }
}
