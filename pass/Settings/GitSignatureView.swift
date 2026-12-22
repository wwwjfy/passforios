//
//  GitSignatureView.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Observation
import PassCore
import PassGit
import PassServices
import PassStorage
import SwiftUI

/// The name and email of new commits. Empty fields fall back to the default signature.
@MainActor
@Observable
final class GitSignatureModel {
    @ObservationIgnored private let settings: Settings
    @ObservationIgnored var onSave: (() -> Void)?

    let namePlaceholder: String
    let emailPlaceholder: String
    var name: String
    var email: String
    var alert: MessageAlert?

    init(environment: AppEnvironment) {
        self.settings = environment.settings
        let signature = environment.passwordStore.gitSignatureForNow
        self.namePlaceholder = signature?.name ?? ""
        self.emailPlaceholder = signature?.email ?? ""
        self.name = settings.gitSignatureName ?? ""
        self.email = settings.gitSignatureEmail ?? ""
    }

    /// Stores a valid signature and calls `onSave`; shows an error otherwise.
    func save() {
        let checkedName = name.isEmpty ? Globals.gitSignatureDefaultName : name
        let checkedEmail = email.isEmpty ? Globals.gitSignatureDefaultEmail : email
        guard GitSignature(name: checkedName, email: checkedEmail).isValid else {
            alert = MessageAlert(title: "Error".localize(), message: "InvalidNameOrEmail".localize())
            return
        }
        settings.gitSignatureName = name.isEmpty ? nil : name
        settings.gitSignatureEmail = email.isEmpty ? nil : email
        onSave?()
    }
}

struct GitSignatureView: View {
    private enum Field {
        case name, email
    }

    @Bindable var model: GitSignatureModel
    @FocusState private var focus: Field?

    var body: some View {
        List {
            LabeledContent("Name".localize()) {
                TextField(model.namePlaceholder, text: $model.name)
                    .focused($focus, equals: .name)
                    .submitLabel(.next)
                    .onSubmit { focus = .email }
            }
            LabeledContent("Email".localize()) {
                TextField(model.emailPlaceholder, text: $model.email)
                    .focused($focus, equals: .email)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .submitLabel(.done)
            }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .navigationTitle("GitSignature".localize())
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save".localize(), action: model.save)
            }
        }
        .messageAlert($model.alert)
    }
}
