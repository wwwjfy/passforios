//
//  GeneralSettingsView.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Observation
import PassCore
import PassServices
import PassStorage
import SwiftUI

@MainActor
@Observable
final class GeneralSettingsModel {
    @ObservationIgnored private let environment: AppEnvironment
    private var settings: Settings { environment.settings }

    init(environment: AppEnvironment) {
        self.environment = environment
        self.isRememberPGPPassphraseOn = environment.settings.isRememberPGPPassphraseOn
        self.isRememberGitCredentialPassphraseOn = environment.settings.isRememberGitCredentialPassphraseOn
        self.isEnableGPGIDOn = environment.settings.isEnableGPGIDOn
        self.isShowFolderOn = environment.settings.isShowFolderOn
        self.isHideUnknownOn = environment.settings.isHideUnknownOn
        self.isHideOTPOn = environment.settings.isHideOTPOn
        self.autoCopyOTP = environment.settings.autoCopyOTP
    }

    var alert: MessageAlert?

    /// Turning it off forgets the remembered PGP key passphrases.
    var isRememberPGPPassphraseOn: Bool {
        didSet {
            settings.isRememberPGPPassphraseOn = isRememberPGPPassphraseOn
            if !isRememberPGPPassphraseOn {
                environment.keychain.removeAllContent(withPrefix: Globals.pgpKeyPassphrase)
            }
        }
    }

    /// Turning it off forgets the remembered git password and SSH key passphrase.
    var isRememberGitCredentialPassphraseOn: Bool {
        didSet {
            settings.isRememberGitCredentialPassphraseOn = isRememberGitCredentialPassphraseOn
            if !isRememberGitCredentialPassphraseOn {
                environment.passwordStore.gitSSHPrivateKeyPassphrase = nil
                environment.passwordStore.gitPassword = nil
            }
        }
    }

    var isEnableGPGIDOn: Bool {
        didSet { settings.isEnableGPGIDOn = isEnableGPGIDOn }
    }

    var isShowFolderOn: Bool {
        didSet {
            settings.isShowFolderOn = isShowFolderOn
            NotificationCenter.default.post(name: .passwordDisplaySettingChanged, object: nil)
        }
    }

    var isHideUnknownOn: Bool {
        didSet {
            settings.isHideUnknownOn = isHideUnknownOn
            NotificationCenter.default.post(name: .passwordDetailDisplaySettingChanged, object: nil)
        }
    }

    var isHideOTPOn: Bool {
        didSet {
            settings.isHideOTPOn = isHideOTPOn
            NotificationCenter.default.post(name: .passwordDetailDisplaySettingChanged, object: nil)
        }
    }

    var autoCopyOTP: Bool {
        didSet { settings.autoCopyOTP = autoCopyOTP }
    }

    func explainHideUnknown() {
        alert = MessageAlert(title: "HideUnknownFields".localize(), message: "HideUnknownFieldsExplanation.".localize())
    }

    func explainHideOTP() {
        let keywords = Constants.OTP_KEYWORDS.joined(separator: ", ")
        alert = MessageAlert(title: "HideOtpFields".localize(), message: "HideOtpFieldsExplanation.".localize(keywords))
    }

    func explainAutoCopyOTP() {
        alert = MessageAlert(title: "AutoCopyOTP".localize(), message: "AutoCopyOTPExplanation.".localize())
    }
}

struct GeneralSettingsView: View {
    @Bindable var model: GeneralSettingsModel
    let showAboutRepository: () -> Void

    var body: some View {
        List {
            SwiftUI.Section {
                DisclosureRow(title: "AboutRepository".localize(), action: showAboutRepository)
            }
            SwiftUI.Section {
                Toggle("RememberPgpKeyPassphrase".localize(), isOn: $model.isRememberPGPPassphraseOn)
                Toggle("RememberGitCredentialPassphrase".localize(), isOn: $model.isRememberGitCredentialPassphraseOn)
            }
            SwiftUI.Section {
                Toggle("EnableGPGID".localize(), isOn: $model.isEnableGPGIDOn)
                Toggle("ShowFolders".localize(), isOn: $model.isShowFolderOn)
                ExplainedToggle(title: "HideUnknownFields".localize(), isOn: $model.isHideUnknownOn, explain: model.explainHideUnknown)
                ExplainedToggle(title: "HideOtpFields".localize(), isOn: $model.isHideOTPOn, explain: model.explainHideOTP)
                ExplainedToggle(title: "AutoCopyOTP".localize(), isOn: $model.autoCopyOTP, explain: model.explainAutoCopyOTP)
            }
        }
        .navigationTitle("General".localize())
        .messageAlert($model.alert)
    }
}
