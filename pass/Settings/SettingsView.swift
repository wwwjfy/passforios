//
//  SettingsView.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Combine
import Observation
import PassCore
import PassCrypto
import PassServices
import PassStorage
import SwiftUI

/// The settings list: the screens below it, the PGP key and the passcode lock.
@MainActor
@Observable
final class SettingsModel {
    static let minimumPasscodeLength = 4

    @ObservationIgnored private let environment: AppEnvironment
    @ObservationIgnored private let progressPresenter: ProgressPresenting
    @ObservationIgnored private let supportsYubiKey: Bool
    @ObservationIgnored private var storeObservation: AnyCancellable?
    /// Asks for the current passcode, then runs the closure once the lock is off the screen.
    @ObservationIgnored var confirmPasscode: ((@escaping () -> Void) -> Void)?

    private var settings: Settings { environment.settings }

    private(set) var passwordRepositoryHost: String?
    private(set) var pgpKey = "NotSet".localize()
    private(set) var hasPasscode = false
    var alert: MessageAlert?
    var showsPGPKeyActions = false
    var confirmsPGPKeyRemoval = false
    var showsPasscodeActions = false
    var setsPasscode = false
    var passcode = ""
    var passcodeConfirmation = ""

    init(environment: AppEnvironment, progressPresenter: ProgressPresenting, supportsYubiKey: Bool = YubiKeyCapabilities.supportsNFC) {
        self.environment = environment
        self.progressPresenter = progressPresenter
        self.supportsYubiKey = supportsYubiKey
        self.storeObservation = environment.passwordStore.observeEvents { [weak self] event in
            if event == .erased {
                self?.refresh()
            }
        }
        refresh()
    }

    func refresh() {
        passwordRepositoryHost = Self.host(of: settings.gitURL)
        hasPasscode = environment.passcodeLock.hasPasscode
        Task { await refreshPGPKey() }
    }

    /// The host of a git URL, also for URLs without a scheme (`user@server:path`).
    static func host(of gitURL: URL) -> String? {
        if gitURL.scheme == nil {
            return URL(string: "scheme://" + gitURL.absoluteString)?.host
        }
        return gitURL.host
    }

    static func pgpKeyLabel(keyIDs: [String], isYubiKeyEnabled: Bool) -> String {
        var label =
            switch keyIDs.count {
            case 0:
                "NotSet".localize()
            case 1:
                keyIDs[0]
            default:
                "Multiple"
            }
        if isYubiKeyEnabled {
            label += "+YubiKey"
        }
        return label
    }

    func refreshPGPKey() async {
        let keyIDs = await (try? environment.pgpAgent.getShortKeyID()) ?? []
        pgpKey = Self.pgpKeyLabel(keyIDs: keyIDs, isYubiKeyEnabled: settings.isYubiKeyEnabled)
    }

    // MARK: - PGP key

    var fileSharingPGPKeyImporter: FileSharingPGPKeyImporter {
        FileSharingPGPKeyImporter(environment: environment)
    }

    var offersYubiKey: Bool {
        supportsYubiKey
    }

    var isYubiKeyEnabled: Bool {
        settings.isYubiKeyEnabled
    }

    func toggleYubiKey() {
        settings.isYubiKeyEnabled.toggle()
        Task { await refreshPGPKey() }
    }

    /// Also offered when no key source is set but keys are still stored: the key source is gone after reinstalling the
    /// app while the keys survive in the keychain, and such keys could not be removed otherwise.
    var canRemovePGPKeys: Bool {
        settings.pgpKeySource != nil
            || environment.keychain.contains(key: PGPKey.PUBLIC.getKeychainKey())
            || environment.keychain.contains(key: PGPKey.PRIVATE.getKeychainKey())
    }

    func savePGPKey(using keyImporter: PGPKeyImporter) async {
        progressPresenter.setAppearance(.light)
        progressPresenter.show(status: "FetchingPgpKey".localize())
        do {
            let keys = try await keyImporter.readKeys()
            try await environment.pgpAgent.importKeys(publicArmoredKey: keys.publicKey, privateArmoredKey: keys.privateKey)
            settings.pgpKeySource = type(of: keyImporter).keySource
            await refreshPGPKey()
            progressPresenter.flashSuccess("Success".localize())
            keyImporter.doAfterImport()
            alert = keyImporter.reminderAfterImport
        } catch {
            progressPresenter.dismiss()
            await refreshPGPKey()
            alert = .error(error)
        }
    }

    func showFileSharingTips() {
        alert = MessageAlert(title: "Tips".localize(), message: "PgpCopyPublicAndPrivateKeyToPass.".localize())
    }

    func removePGPKeys() async {
        environment.keychain.removeContent(for: PGPKey.PUBLIC.getKeychainKey())
        environment.keychain.removeContent(for: PGPKey.PRIVATE.getKeychainKey())
        environment.keychain.removeAllContent(withPrefix: Globals.pgpKeyPassphrase)
        settings.pgpKeySource = nil
        await environment.pgpAgent.uninitKeys()
        pgpKey = "NotSet".localize()
    }

    // MARK: - Passcode

    func selectPasscodeLock() {
        if hasPasscode {
            showsPasscodeActions = true
        } else {
            askForNewPasscode()
        }
    }

    private func askForNewPasscode() {
        passcode = ""
        passcodeConfirmation = ""
        setsPasscode = true
    }

    var isNewPasscodeValid: Bool {
        passcode == passcodeConfirmation && passcode.count >= Self.minimumPasscodeLength
    }

    func saveNewPasscode() {
        guard isNewPasscodeValid else {
            return
        }
        environment.passcodeLock.save(passcode: passcode)
        passcode = ""
        passcodeConfirmation = ""
        hasPasscode = environment.passcodeLock.hasPasscode
    }

    func changePasscode() {
        confirmPasscode? { [weak self] in
            // "Forgot your passcode?" on the lock screen erases the passcode as well.
            guard let self, environment.passcodeLock.hasPasscode else {
                return
            }
            askForNewPasscode()
        }
    }

    func removePasscode() {
        confirmPasscode? { [weak self] in
            guard let self else {
                return
            }
            environment.passcodeLock.delete()
            hasPasscode = environment.passcodeLock.hasPasscode
        }
    }
}

struct SettingsView: View {
    struct Navigation {
        var showGeneral: () -> Void = {}
        var showPasswordRepository: () -> Void = {}
        var importPGPKey: (SettingsCoordinator.KeyImportForm) -> Void = { _ in }
        var showAdvanced: () -> Void = {}
        var showAbout: () -> Void = {}
        var onAppear: () -> Void = {}
    }

    @Bindable var model: SettingsModel
    let navigation: Navigation

    var body: some View {
        List {
            SwiftUI.Section {
                DisclosureRow(title: "General".localize(), action: navigation.showGeneral)
                DisclosureRow(title: "PasswordRepository".localize(), value: model.passwordRepositoryHost ?? "", action: navigation.showPasswordRepository)
                DisclosureRow(title: "PgpKey".localize(), value: model.pgpKey) { model.showsPGPKeyActions = true }
                    .confirmationDialog("PgpKey".localize(), isPresented: $model.showsPGPKeyActions) { pgpKeyActions }
            }
            SwiftUI.Section("Security".localize()) {
                DisclosureRow(title: "PasscodeLock".localize(), value: (model.hasPasscode ? "On" : "Off").localize(), action: model.selectPasscodeLock)
                    .confirmationDialog("PasscodeLock".localize(), isPresented: $model.showsPasscodeActions) {
                        Button("RemovePasscode".localize(), role: .destructive, action: model.removePasscode)
                        Button("ChangePasscode".localize(), action: model.changePasscode)
                        Button("Cancel".localize(), role: .cancel) {}
                    }
            }
            SwiftUI.Section {
                DisclosureRow(title: "Advanced".localize(), action: navigation.showAdvanced)
            }
            SwiftUI.Section {
                DisclosureRow(title: "About".localize(), action: navigation.showAbout)
            }
        }
        .navigationTitle("Settings".localize())
        .onAppear {
            model.refresh()
            navigation.onAppear()
        }
        .alert("SetPasscode".localize(), isPresented: $model.setsPasscode) {
            SecureField("Passcode".localize(), text: $model.passcode)
            SecureField("PasswordConfirmation".localize(), text: $model.passcodeConfirmation)
            Button("Save".localize(), action: model.saveNewPasscode)
                .disabled(!model.isNewPasscodeValid)
            Button("Cancel".localize(), role: .cancel) {}
        } message: {
            Text("FillInAppPasscode.".localize())
        }
        .alert("RemovePgpKeys".localize(), isPresented: $model.confirmsPGPKeyRemoval) {
            Button("Remove".localize(), role: .destructive) {
                Task { await model.removePGPKeys() }
            }
            Button("Cancel".localize(), role: .cancel) {}
        }
        .messageAlert($model.alert)
    }

    @ViewBuilder private var pgpKeyActions: some View {
        Button(PGPKeyURLImportModel.menuLabel) { navigation.importPGPKey(.url) }
        Button(PGPKeyArmorImportModel.menuLabel) { navigation.importPGPKey(.armor) }
        Button(PGPKeyFileImportModel.menuLabel) { navigation.importPGPKey(.file) }
        let fileSharing = model.fileSharingPGPKeyImporter
        if fileSharing.isReadyToUse() {
            Button("\(FileSharingPGPKeyImporter.menuLabel) (\("Import".localize()))") {
                Task { await model.savePGPKey(using: fileSharing) }
            }
        } else {
            Button("\(FileSharingPGPKeyImporter.menuLabel) (\("Tips".localize()))", action: model.showFileSharingTips)
        }
        if model.offersYubiKey {
            Button(model.isYubiKeyEnabled ? "✓ YubiKey" : "YubiKey", action: model.toggleYubiKey)
        }
        if model.canRemovePGPKeys {
            Button("RemovePgpKeys".localize(), role: .destructive) { model.confirmsPGPKeyRemoval = true }
        }
        Button("Cancel".localize(), role: .cancel) {}
    }
}
