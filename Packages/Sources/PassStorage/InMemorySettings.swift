//
//  InMemorySettings.swift
//  PassStorage
//

import Foundation
import PassCore
import Synchronization

/// `Settings` kept in memory, for tests. Defaults must match `UserDefaultsSettings` on an empty suite
/// (checked by `SettingsTest`).
public final class InMemorySettings: Settings {
    private struct Values {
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
    }

    private let values = Mutex(Values())

    public init() {}

    public var pgpKeySource: KeySource? {
        get { self[\.pgpKeySource] }
        set { self[\.pgpKeySource] = newValue }
    }

    public var pgpPublicKeyURL: URL? {
        get { self[\.pgpPublicKeyURL] }
        set { self[\.pgpPublicKeyURL] = newValue }
    }

    public var pgpPrivateKeyURL: URL? {
        get { self[\.pgpPrivateKeyURL] }
        set { self[\.pgpPrivateKeyURL] = newValue }
    }

    public var isYubiKeyEnabled: Bool {
        get { self[\.isYubiKeyEnabled] }
        set { self[\.isYubiKeyEnabled] = newValue }
    }

    public var pgpPublicKeyArmor: String? {
        get { self[\.pgpPublicKeyArmor] }
        set { self[\.pgpPublicKeyArmor] = newValue }
    }

    public var pgpPrivateKeyArmor: String? {
        get { self[\.pgpPrivateKeyArmor] }
        set { self[\.pgpPrivateKeyArmor] = newValue }
    }

    public var gitSSHPrivateKeyArmor: String? {
        get { self[\.gitSSHPrivateKeyArmor] }
        set { self[\.gitSSHPrivateKeyArmor] = newValue }
    }

    public var passcodeKey: String? {
        get { self[\.passcodeKey] }
        set { self[\.passcodeKey] = newValue }
    }

    public var gitURL: URL {
        get { self[\.gitURL] }
        set { self[\.gitURL] = newValue }
    }

    public var gitAuthenticationMethod: GitAuthenticationMethod {
        get { self[\.gitAuthenticationMethod] }
        set { self[\.gitAuthenticationMethod] = newValue }
    }

    public var gitUsername: String {
        get { self[\.gitUsername] }
        set { self[\.gitUsername] = newValue }
    }

    public var gitBranchName: String {
        get { self[\.gitBranchName] }
        set { self[\.gitBranchName] = newValue }
    }

    public var gitSSHPrivateKeyURL: URL? {
        get { self[\.gitSSHPrivateKeyURL] }
        set { self[\.gitSSHPrivateKeyURL] = newValue }
    }

    public var gitSSHKeySource: KeySource? {
        get { self[\.gitSSHKeySource] }
        set { self[\.gitSSHKeySource] = newValue }
    }

    public var gitSignatureName: String? {
        get { self[\.gitSignatureName] }
        set { self[\.gitSignatureName] = newValue }
    }

    public var gitSignatureEmail: String? {
        get { self[\.gitSignatureEmail] }
        set { self[\.gitSignatureEmail] = newValue }
    }

    public var lastSyncedTime: Date? {
        get { self[\.lastSyncedTime] }
        set { self[\.lastSyncedTime] = newValue }
    }

    public var migrationVersion: Int {
        get { self[\.migrationVersion] }
        set { self[\.migrationVersion] = newValue }
    }

    public var isHideUnknownOn: Bool {
        get { self[\.isHideUnknownOn] }
        set { self[\.isHideUnknownOn] = newValue }
    }

    public var isHideOTPOn: Bool {
        get { self[\.isHideOTPOn] }
        set { self[\.isHideOTPOn] = newValue }
    }

    public var isRememberPGPPassphraseOn: Bool {
        get { self[\.isRememberPGPPassphraseOn] }
        set { self[\.isRememberPGPPassphraseOn] = newValue }
    }

    public var isRememberGitCredentialPassphraseOn: Bool {
        get { self[\.isRememberGitCredentialPassphraseOn] }
        set { self[\.isRememberGitCredentialPassphraseOn] = newValue }
    }

    public var isEnableGPGIDOn: Bool {
        get { self[\.isEnableGPGIDOn] }
        set { self[\.isEnableGPGIDOn] = newValue }
    }

    public var isShowFolderOn: Bool {
        get { self[\.isShowFolderOn] }
        set { self[\.isShowFolderOn] = newValue }
    }

    public var isHidePasswordImagesOn: Bool {
        get { self[\.isHidePasswordImagesOn] }
        set { self[\.isHidePasswordImagesOn] = newValue }
    }

    public var searchDefault: SearchBarScope? {
        get { self[\.searchDefault] }
        set { self[\.searchDefault] = newValue }
    }

    public var passwordGenerator: PasswordGenerator {
        get { self[\.passwordGenerator] }
        set { self[\.passwordGenerator] = newValue }
    }

    public var encryptInArmored: Bool {
        get { self[\.encryptInArmored] }
        set { self[\.encryptInArmored] = newValue }
    }

    public var autoCopyOTP: Bool {
        get { self[\.autoCopyOTP] }
        set { self[\.autoCopyOTP] = newValue }
    }

    public func removeAll() {
        values.withLock { $0 = Values() }
    }

    private subscript<Value: Sendable>(keyPath: WritableKeyPath<Values, Value>) -> Value {
        get { values.withLock { $0[keyPath: keyPath] } }
        set { values.withLock { $0[keyPath: keyPath] = newValue } }
    }
}
