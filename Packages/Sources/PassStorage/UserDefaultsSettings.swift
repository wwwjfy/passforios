//
//  UserDefaultsSettings.swift
//  PassStorage
//
//  Created by Mingshen Sun on 21/1/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import Foundation
import PassCore

public let Defaults: Settings = UserDefaultsSettings(
    defaults: UserDefaults(suiteName: UITestMode.isEnabled ? UITestMode.defaultsSuiteName : Globals.groupIdentifier)!
)

/// `Settings` stored in a `UserDefaults` suite.
///
/// Installed versions depend on the key names and encodings: enums are stored as their raw value, `PasswordGenerator` as
/// JSON data, and URLs with `UserDefaults.set(_: URL?, forKey:)`.
public final class UserDefaultsSettings: Settings {
    private enum Key: String {
        case pgpKeySource
        case pgpPublicKeyURL
        case pgpPrivateKeyURL
        case isYubiKeyEnabled
        case pgpPublicKeyArmor
        case pgpPrivateKeyArmor
        case gitSSHPrivateKeyArmor
        case passcodeKey
        case gitURL
        case gitAuthenticationMethod
        case gitUsername
        case gitBranchName
        case gitSSHPrivateKeyURL
        case gitSSHKeySource
        case gitSignatureName
        case gitSignatureEmail
        case lastSyncedTime
        case migrationVersion
        case isHideUnknownOn
        case isHideOTPOn
        case isRememberPGPPassphraseOn
        case isRememberGitCredentialPassphraseOn
        case isEnableGPGIDOn
        case isShowFolderOn
        case isHidePasswordImagesOn
        case searchDefault
        case passwordGenerator
        case encryptInArmored
        case autoCopyOTP
    }

    /// `UserDefaults` can be used from any thread.
    private nonisolated(unsafe) let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public var pgpKeySource: KeySource? {
        get { rawRepresentable(for: .pgpKeySource) }
        set { set(newValue?.rawValue, for: .pgpKeySource) }
    }

    public var pgpPublicKeyURL: URL? {
        get { defaults.url(forKey: Key.pgpPublicKeyURL.rawValue) }
        set { set(newValue, for: .pgpPublicKeyURL) }
    }

    public var pgpPrivateKeyURL: URL? {
        get { defaults.url(forKey: Key.pgpPrivateKeyURL.rawValue) }
        set { set(newValue, for: .pgpPrivateKeyURL) }
    }

    public var isYubiKeyEnabled: Bool {
        get { bool(for: .isYubiKeyEnabled) }
        set { set(newValue, for: .isYubiKeyEnabled) }
    }

    public var pgpPublicKeyArmor: String? {
        get { defaults.string(forKey: Key.pgpPublicKeyArmor.rawValue) }
        set { set(newValue, for: .pgpPublicKeyArmor) }
    }

    public var pgpPrivateKeyArmor: String? {
        get { defaults.string(forKey: Key.pgpPrivateKeyArmor.rawValue) }
        set { set(newValue, for: .pgpPrivateKeyArmor) }
    }

    public var gitSSHPrivateKeyArmor: String? {
        get { defaults.string(forKey: Key.gitSSHPrivateKeyArmor.rawValue) }
        set { set(newValue, for: .gitSSHPrivateKeyArmor) }
    }

    public var passcodeKey: String? {
        get { defaults.string(forKey: Key.passcodeKey.rawValue) }
        set { set(newValue, for: .passcodeKey) }
    }

    public var gitURL: URL {
        get { defaults.url(forKey: Key.gitURL.rawValue) ?? URL(string: "https://")! }
        set { set(newValue, for: .gitURL) }
    }

    public var gitAuthenticationMethod: GitAuthenticationMethod {
        get { rawRepresentable(for: .gitAuthenticationMethod) ?? .password }
        set { set(newValue.rawValue, for: .gitAuthenticationMethod) }
    }

    public var gitUsername: String {
        get { defaults.string(forKey: Key.gitUsername.rawValue) ?? "git" }
        set { set(newValue, for: .gitUsername) }
    }

    public var gitBranchName: String {
        get { defaults.string(forKey: Key.gitBranchName.rawValue) ?? "master" }
        set { set(newValue, for: .gitBranchName) }
    }

    public var gitSSHPrivateKeyURL: URL? {
        get { defaults.url(forKey: Key.gitSSHPrivateKeyURL.rawValue) }
        set { set(newValue, for: .gitSSHPrivateKeyURL) }
    }

    public var gitSSHKeySource: KeySource? {
        get { rawRepresentable(for: .gitSSHKeySource) }
        set { set(newValue?.rawValue, for: .gitSSHKeySource) }
    }

    public var gitSignatureName: String? {
        get { defaults.string(forKey: Key.gitSignatureName.rawValue) }
        set { set(newValue, for: .gitSignatureName) }
    }

    public var gitSignatureEmail: String? {
        get { defaults.string(forKey: Key.gitSignatureEmail.rawValue) }
        set { set(newValue, for: .gitSignatureEmail) }
    }

    public var lastSyncedTime: Date? {
        get { defaults.object(forKey: Key.lastSyncedTime.rawValue) as? Date }
        set { set(newValue, for: .lastSyncedTime) }
    }

    public var migrationVersion: Int {
        get { defaults.integer(forKey: Key.migrationVersion.rawValue) }
        set { set(newValue, for: .migrationVersion) }
    }

    public var isHideUnknownOn: Bool {
        get { bool(for: .isHideUnknownOn) }
        set { set(newValue, for: .isHideUnknownOn) }
    }

    public var isHideOTPOn: Bool {
        get { bool(for: .isHideOTPOn) }
        set { set(newValue, for: .isHideOTPOn) }
    }

    public var isRememberPGPPassphraseOn: Bool {
        get { bool(for: .isRememberPGPPassphraseOn) }
        set { set(newValue, for: .isRememberPGPPassphraseOn) }
    }

    public var isRememberGitCredentialPassphraseOn: Bool {
        get { bool(for: .isRememberGitCredentialPassphraseOn) }
        set { set(newValue, for: .isRememberGitCredentialPassphraseOn) }
    }

    public var isEnableGPGIDOn: Bool {
        get { bool(for: .isEnableGPGIDOn) }
        set { set(newValue, for: .isEnableGPGIDOn) }
    }

    public var isShowFolderOn: Bool {
        get { bool(for: .isShowFolderOn, default: true) }
        set { set(newValue, for: .isShowFolderOn) }
    }

    public var isHidePasswordImagesOn: Bool {
        get { bool(for: .isHidePasswordImagesOn) }
        set { set(newValue, for: .isHidePasswordImagesOn) }
    }

    public var searchDefault: SearchBarScope? {
        get { rawRepresentable(for: .searchDefault) ?? .all }
        set { set(newValue?.rawValue, for: .searchDefault) }
    }

    public var passwordGenerator: PasswordGenerator {
        get { decoded(for: .passwordGenerator) ?? PasswordGenerator() }
        set { setEncoded(newValue, for: .passwordGenerator) }
    }

    public var encryptInArmored: Bool {
        get { bool(for: .encryptInArmored) }
        set { set(newValue, for: .encryptInArmored) }
    }

    public var autoCopyOTP: Bool {
        get { bool(for: .autoCopyOTP) }
        set { set(newValue, for: .autoCopyOTP) }
    }

    public func removeAll() {
        for key in defaults.dictionaryRepresentation().keys {
            defaults.removeObject(forKey: key)
        }
    }

    private func bool(for key: Key, default defaultValue: Bool = false) -> Bool {
        defaults.object(forKey: key.rawValue) == nil ? defaultValue : defaults.bool(forKey: key.rawValue)
    }

    private func rawRepresentable<Value: RawRepresentable>(for key: Key) -> Value? {
        (defaults.object(forKey: key.rawValue) as? Value.RawValue).flatMap(Value.init(rawValue:))
    }

    private func decoded<Value: Decodable>(for key: Key) -> Value? {
        defaults.data(forKey: key.rawValue).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    private func set(_ value: Any?, for key: Key) {
        defaults.set(value, forKey: key.rawValue)
    }

    /// URLs need their own `UserDefaults` setter, because they are not property list values.
    private func set(_ value: URL?, for key: Key) {
        defaults.set(value, forKey: key.rawValue)
    }

    private func setEncoded(_ value: some Encodable, for key: Key) {
        do {
            try set(JSONEncoder().encode(value), for: key)
        } catch {
            assertionFailure("Failed to encode the value for \(key.rawValue): \(error)")
        }
    }
}
