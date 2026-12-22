//
//  AdvancedSettingsView.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import AuthenticationServices
import Observation
import PassCore
import PassServices
import PassStorage
import SwiftUI

@MainActor
@Observable
final class AdvancedSettingsModel {
    enum Confirmation {
        case discardLocalChanges, erase
    }

    @ObservationIgnored private let environment: AppEnvironment
    @ObservationIgnored private let progressPresenter: ProgressPresenting
    @ObservationIgnored private let clearCredentialIdentities: () async throws -> Void
    /// Called after the store was erased or its local changes were discarded.
    @ObservationIgnored var onStoreReset: (() -> Void)?

    private var settings: Settings { environment.settings }

    var encryptInArmored: Bool {
        didSet { settings.encryptInArmored = encryptInArmored }
    }

    /// "Name <email>", or `nil` while no signature is set.
    private(set) var gitSignature: String?
    var confirmation: Confirmation?
    var alert: MessageAlert?

    init(
        environment: AppEnvironment,
        progressPresenter: ProgressPresenting,
        clearCredentialIdentities: @escaping () async throws -> Void = { try await ASCredentialIdentityStore.shared.removeAllCredentialIdentities() }
    ) {
        self.environment = environment
        self.progressPresenter = progressPresenter
        self.clearCredentialIdentities = clearCredentialIdentities
        self.encryptInArmored = environment.settings.encryptInArmored
        refreshGitSignature()
    }

    func refreshGitSignature() {
        guard settings.gitSignatureName != nil || settings.gitSignatureEmail != nil else {
            gitSignature = nil
            return
        }
        let signature = environment.passwordStore.gitSignatureForNow
        gitSignature = "\(signature?.name ?? "") <\(signature?.email ?? "")>"
    }

    func erase() async {
        progressPresenter.show(status: "Erasing...".localize())
        await environment.passwordStore.erase()
        onStoreReset?()
        progressPresenter.flashSuccess("Done".localize())
    }

    func discardLocalChanges() async {
        progressPresenter.show(status: "Resetting...".localize())
        do {
            let numberDiscarded = try await environment.passwordStore.reset()
            onStoreReset?()
            progressPresenter.flashSuccess("DiscardedCommits(%d)".localize(numberDiscarded))
        } catch {
            progressPresenter.dismiss()
            alert = .error(error)
        }
    }

    func clearSuggestions() async {
        do {
            try await clearCredentialIdentities()
            progressPresenter.flashSuccess("Done".localize())
        } catch {
            progressPresenter.flashError("FailedToClearQuickTypeSuggestions".localize(error))
        }
    }
}

struct AdvancedSettingsView: View {
    @Bindable var model: AdvancedSettingsModel
    let showGitSignature: () -> Void

    var body: some View {
        List {
            SwiftUI.Section("GpgConfiguration".localize()) {
                Toggle("EncryptInArmored".localize(), isOn: $model.encryptInArmored)
            }
            SwiftUI.Section("GitConfiguration".localize()) {
                DisclosureRow(
                    title: "GitSignature".localize(),
                    value: model.gitSignature ?? "NotSet".localize(),
                    valueFont: model.gitSignature == nil ? .body : .footnote,
                    action: showGitSignature
                )
            }
            SwiftUI.Section("QuickTypeBar".localize()) {
                Button("ClearSavedSuggestions".localize()) {
                    Task { await model.clearSuggestions() }
                }
                .foregroundStyle(Color.primary)
            }
            SwiftUI.Section("PasswordStoreData".localize()) {
                Button("DiscardAllLocalChanges".localize(), role: .destructive) { model.confirmation = .discardLocalChanges }
                Button("EraseAllPasswordStoreData".localize(), role: .destructive) { model.confirmation = .erase }
            }
        }
        .navigationTitle("Advanced".localize())
        .alert(title, isPresented: isConfirming, presenting: model.confirmation) { confirmation in
            switch confirmation {
            case .discardLocalChanges:
                Button("DiscardAllLocalChanges".localize(), role: .destructive) {
                    Task { await model.discardLocalChanges() }
                }
            case .erase:
                Button("ErasePasswordStoreData".localize(), role: .destructive) {
                    Task { await model.erase() }
                }
            }
            Button("Dismiss".localize(), role: .cancel) {}
        } message: { confirmation in
            switch confirmation {
            case .discardLocalChanges:
                Text("DiscardExplanation.".localize())
            case .erase:
                Text("EraseExplanation.".localize())
            }
        }
        .messageAlert($model.alert)
    }

    private var title: String {
        switch model.confirmation {
        case .discardLocalChanges:
            "DiscardAllLocalChanges?".localize()
        case .erase:
            "ErasePasswordStoreData?".localize()
        case nil:
            ""
        }
    }

    private var isConfirming: Binding<Bool> {
        Binding(
            get: { model.confirmation != nil },
            set: { isConfirming in
                if !isConfirming {
                    model.confirmation = nil
                }
            }
        )
    }
}
