//
//  GitRepositorySettingsView.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation
import Observation
import PassCore
import PassGit
import PassServices
import PassStorage
import SwiftUI

/// The git server form: repository URL, branch, user name and authentication method. Clone replaces the local
/// repository with the remote one.
@MainActor
@Observable
final class GitRepositorySettingsModel {
    struct CloneRequest: Equatable {
        let url: URL
        let branch: String
        let username: String
    }

    enum Prompt {
        case overwrite(CloneRequest), saveCredential
    }

    typealias PassphraseProviderFactory = (_ willPresent: @escaping @MainActor () -> Void) -> PassphraseProvider

    @ObservationIgnored private let environment: AppEnvironment
    @ObservationIgnored private let progressPresenter: ProgressPresenting
    @ObservationIgnored private let makePassphraseProvider: PassphraseProviderFactory
    /// Called after a successful clone.
    @ObservationIgnored var onSave: (() -> Void)?
    @ObservationIgnored var showSSHKeyForm: ((SettingsCoordinator.KeyImportForm) -> Void)?

    private var settings: Settings { environment.settings }

    var url: String
    var branch: String
    var username: String
    private(set) var authenticationMethod: GitAuthenticationMethod
    private(set) var hasSSHKey = false
    var alert: MessageAlert?
    var prompt: Prompt?
    var showsSSHKeyActions = false
    var confirmsSSHKeyRemoval = false

    init(environment: AppEnvironment, progressPresenter: ProgressPresenting, makePassphraseProvider: @escaping PassphraseProviderFactory) {
        self.environment = environment
        self.progressPresenter = progressPresenter
        self.makePassphraseProvider = makePassphraseProvider
        self.url = environment.settings.gitURL.absoluteString
        self.branch = environment.settings.gitBranchName
        self.username = environment.settings.gitUsername
        self.authenticationMethod = environment.settings.gitAuthenticationMethod
        refresh()
    }

    var fileSharingSSHKeyImporter: FileSharingSSHKeyImporter {
        FileSharingSSHKeyImporter(environment: environment)
    }

    /// Checks whether an SSH key is stored and which authentication method is selected.
    func refresh() {
        hasSSHKey = environment.keychain.contains(key: SSHKey.PRIVATE.getKeychainKey())
        authenticationMethod = settings.gitAuthenticationMethod
    }

    func select(_ method: GitAuthenticationMethod) {
        if method == .key, !hasSSHKey {
            alert = MessageAlert(title: "CannotSelectSshKey".localize(), message: "PleaseSetupSshKeyFirst.".localize())
            setAuthenticationMethod(.password)
            return
        }
        setAuthenticationMethod(method)
    }

    private func setAuthenticationMethod(_ method: GitAuthenticationMethod) {
        settings.gitAuthenticationMethod = method
        authenticationMethod = method
    }

    func showURLFormatHelp() {
        let message = """
        https://example.com[:port]/project.git
        ssh://[user@]server[:port]/project.git
        [user@]server:project.git (no scheme)
        """
        alert = MessageAlert(title: "Git URL Format", message: message)
    }

    /// Checks the form and returns what to clone, or the reason it cannot be saved.
    static func cloneRequest(url: String, branch: String, username: String) -> Result<CloneRequest, CloneRequestError> {
        guard let gitURL = URL(string: url.trimmed) else {
            return .failure(CloneRequestError("SetGitRepositoryUrl".localize()))
        }
        let branch = branch.trimmed
        guard !branch.isEmpty else {
            return .failure(CloneRequestError("SpecifyBranchName.".localize()))
        }
        switch gitURL.scheme {
        case "http", "https", "ssh":
            if let urlUsername = gitURL.user, urlUsername != username.trimmed {
                return .failure(CloneRequestError("CheckEnteredUsername.".localize()))
            }
        case "file", nil:
            break
        default:
            return .failure(CloneRequestError("Protocol is not supported"))
        }
        return .success(CloneRequest(url: gitURL, branch: branch, username: (gitURL.user ?? username).trimmed))
    }

    /// Clone: asks before overwriting an existing repository.
    func save() {
        switch Self.cloneRequest(url: url, branch: branch, username: username) {
        case let .failure(error):
            alert = MessageAlert(title: "CannotSave".localize(), message: error.message)
        case let .success(request):
            if environment.passwordStore.repositoryExists() {
                prompt = .overwrite(request)
            } else {
                Task { await clone(request) }
            }
        }
    }

    func clone(_ request: CloneRequest) async {
        settings.gitURL = request.url
        settings.gitBranchName = request.branch
        settings.gitUsername = request.username

        // Remember the git password or passphrase for now; after the clone users decide whether to keep it.
        settings.isRememberGitCredentialPassphraseOn = true
        let progressPresenter = progressPresenter
        let passwordStore = environment.passwordStore
        let gitCredential = GitCredential.from(
            authenticationMethod: settings.gitAuthenticationMethod,
            userName: settings.gitUsername,
            keyStore: environment.keychain,
            settings: settings
        )
        let passphraseProvider = makePassphraseProvider { progressPresenter.dismiss() }
        let branch = request.branch
        do {
            let transferProgress: TransferProgressHandler = { progress, _ in
                Task { @MainActor in
                    progressPresenter.showProgress(progress.receivedFraction, status: "Cloning Remote Repository")
                }
            }
            let checkoutProgress: CheckoutProgressHandler = { progress in
                Task { @MainActor in
                    progressPresenter.showProgress(progress.fractionCompleted, status: "CheckingOutBranch".localize(branch))
                }
            }
            try await gitCredential.withCredentialOptions(passphraseProvider: passphraseProvider) { options in
                try await passwordStore.cloneRepository(
                    remoteRepoURL: request.url,
                    branchName: branch,
                    options: options,
                    transferProgressBlock: transferProgress,
                    checkoutProgressBlock: checkoutProgress
                )
            }
            guard FileManager.default.fileExists(atPath: passwordStore.storeURL.appendingPathComponent(".gpg-id").path) else {
                await passwordStore.eraseStoreData()
                progressPresenter.dismiss { [weak self] in
                    self?.alert = MessageAlert(title: "Error".localize(), message: "NoProperPassRepo.".localize())
                }
                return
            }
            progressPresenter.dismiss { [weak self] in
                self?.prompt = .saveCredential
            }
        } catch {
            progressPresenter.dismiss()
            await passwordStore.eraseStoreData()
            alert = .error(error)
        }
    }

    func saveCredential(_ isSaved: Bool) {
        settings.isRememberGitCredentialPassphraseOn = isSaved
        if !isSaved {
            environment.passwordStore.gitPassword = nil
            environment.passwordStore.gitSSHPrivateKeyPassphrase = nil
        }
        onSave?()
    }

    func importSSHKey(using keyImporter: SSHKeyImporter) async {
        do {
            try await keyImporter.importKeys()
            progressPresenter.flashSuccess("Imported".localize())
            settings.gitSSHKeySource = type(of: keyImporter).keySource
            refresh()
            setAuthenticationMethod(.key)
        } catch {
            alert = .error(error)
        }
    }

    func showFileSharingTips() {
        alert = MessageAlert(title: "Tips".localize(), message: "SshCopyPrivateKeyToPass.".localize())
    }

    var canRemoveSSHKey: Bool {
        settings.gitSSHKeySource != nil
    }

    func removeSSHKey() {
        environment.passwordStore.removeGitSSHKeys()
        settings.gitSSHKeySource = nil
        refresh()
        setAuthenticationMethod(.password)
    }
}

struct CloneRequestError: Error, Equatable {
    let message: String

    init(_ message: String) {
        self.message = message
    }
}

struct GitRepositorySettingsView: View {
    private enum Field {
        case url, branch, username
    }

    @Bindable var model: GitRepositorySettingsModel
    @FocusState private var focus: Field?

    var body: some View {
        List {
            SwiftUI.Section("GitRepositoryUrl".localize()) {
                HStack {
                    TextField("GitRepositoryUrl".localize(), text: $model.url)
                        .keyboardType(.URL)
                        .focused($focus, equals: .url)
                        .submitLabel(.next)
                        .onSubmit { focus = .username }
                    infoButton(model.showURLFormatHelp)
                }
            }
            SwiftUI.Section("BranchName".localize()) {
                TextField("BranchName".localize(), text: $model.branch)
                    .focused($focus, equals: .branch)
                    .submitLabel(.done)
            }
            SwiftUI.Section("Username".localize()) {
                TextField("Username".localize(), text: $model.username)
                    .focused($focus, equals: .username)
                    .submitLabel(.done)
            }
            SwiftUI.Section("AuthenticationMethod".localize()) {
                authenticationRow("Password".localize(), method: .password, isEnabled: true)
                HStack {
                    authenticationRow("SshKey".localize(), method: .key, isEnabled: model.hasSSHKey)
                    infoButton { model.showsSSHKeyActions = true }
                        .accessibilityIdentifier("sshKeyActions")
                        .confirmationDialog("SshKey".localize(), isPresented: $model.showsSSHKeyActions) {
                            sshKeyActions
                        }
                }
            }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .navigationTitle("GitServer".localize())
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Clone".localize(), action: model.save)
            }
        }
        .onAppear(perform: model.refresh)
        .alert(promptTitle, isPresented: isPrompting, presenting: model.prompt) { prompt in
            switch prompt {
            case let .overwrite(request):
                Button("Overwrite".localize(), role: .destructive) {
                    Task { await model.clone(request) }
                }
                Button("Cancel".localize(), role: .cancel) {}
            case .saveCredential:
                Button("No".localize()) { model.saveCredential(false) }
                Button("Yes".localize(), role: .destructive) { model.saveCredential(true) }
            }
        } message: { prompt in
            switch prompt {
            case .overwrite:
                Text("OperationWillOverwriteData.".localize())
            case .saveCredential:
                Text("WantToSaveGitCredential?".localize())
            }
        }
        .alert("RemoveSShKeys".localize(), isPresented: $model.confirmsSSHKeyRemoval) {
            Button("Remove".localize(), role: .destructive, action: model.removeSSHKey)
            Button("Cancel".localize(), role: .cancel) {}
        }
        .messageAlert($model.alert)
    }

    @ViewBuilder private var sshKeyActions: some View {
        Button(SSHKeyURLImportTableViewController.menuLabel) { model.showSSHKeyForm?(.url) }
        Button(SSHKeyArmorImportTableViewController.menuLabel) { model.showSSHKeyForm?(.armor) }
        Button(SSHKeyFileImportTableViewController.menuLabel) { model.showSSHKeyForm?(.file) }
        let fileSharing = model.fileSharingSSHKeyImporter
        if fileSharing.isReadyToUse() {
            Button("\(FileSharingSSHKeyImporter.menuLabel) (\("Import".localize()))") {
                Task { await model.importSSHKey(using: fileSharing) }
            }
        } else {
            Button("\(FileSharingSSHKeyImporter.menuLabel) (\("Tips".localize()))", action: model.showFileSharingTips)
        }
        if model.canRemoveSSHKey {
            Button("RemoveSShKeys".localize(), role: .destructive) { model.confirmsSSHKeyRemoval = true }
        }
        Button("Cancel".localize(), role: .cancel) {}
    }

    private func authenticationRow(_ title: String, method: GitAuthenticationMethod, isEnabled: Bool) -> some View {
        Button {
            model.select(method)
        } label: {
            HStack {
                Text(title)
                    .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
                Spacer()
                if model.authenticationMethod == method {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityLabel("Selected")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
    }

    private func infoButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "info.circle")
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Help".localize())
    }

    private var promptTitle: String {
        switch model.prompt {
        case .overwrite:
            "Overwrite?".localize()
        case .saveCredential:
            "Done".localize()
        case nil:
            ""
        }
    }

    private var isPrompting: Binding<Bool> {
        Binding(
            get: { model.prompt != nil },
            set: { isPrompting in
                if !isPrompting {
                    model.prompt = nil
                }
            }
        )
    }
}
