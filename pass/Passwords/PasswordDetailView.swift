//
//  PasswordDetailView.swift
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
import PassUI
import SwiftUI
import UIKit

/// A decrypted password: its fields, the one-time password, copying and revealing, and saving the edit form's changes.
@MainActor
@Observable
final class PasswordDetailModel {
    typealias YubiKeyDecrypt = @Sendable (_ encryptedData: Data, _ pin: String) async throws -> Data

    /// What the detail asks its coordinator to do.
    struct Navigation {
        var edit: (Password) -> Void = { _ in }
        var showRaw: (Password) -> Void = { _ in }
        /// Returns to the list the password was opened from.
        var leave: () -> Void = {}
        /// The password no longer exists.
        var leaveToRoot: () -> Void = {}
        var open: (URL) -> Void = { _ in }
    }

    enum FieldKind {
        case password, hotp, url, other
    }

    struct Field: Identifiable, Equatable {
        let id: String
        let title: String
        let content: String

        var kind: FieldKind {
            if title.caseInsensitiveCompare(Constants.PASSWORD_KEYWORD) == .orderedSame {
                return .password
            }
            if title.caseInsensitiveCompare("HmacBased".localize()) == .orderedSame {
                return .hotp
            }
            if title.lowercased().contains("url") {
                return .url
            }
            return .other
        }

        var isConcealable: Bool {
            kind == .password || kind == .hotp
        }
    }

    struct Section: Identifiable, Equatable {
        static let oneTimePasswordID = "otp"

        let id: String
        let header: String?
        var fields: [Field]

        init(id: String, fields: [AdditionField], header: String? = nil) {
            self.id = id
            self.header = header
            self.fields = fields.enumerated().map { Field(id: "\(id)-\($0.offset)", title: $0.element.title, content: $0.element.content) }
        }
    }

    @ObservationIgnored private let environment: AppEnvironment
    @ObservationIgnored private let progressPresenter: ProgressPresenting
    @ObservationIgnored private let makePassphraseProvider: () -> PassphraseProvider
    @ObservationIgnored private let usesYubiKey: Bool
    @ObservationIgnored private let yubiKeyDecrypt: YubiKeyDecrypt
    @ObservationIgnored private var observations: [AnyCancellable] = []
    @ObservationIgnored private var hasAppeared = false
    @ObservationIgnored private var areChangesDiscarded = false
    @ObservationIgnored private var yubiKeyEncryptedData: Data?
    /// A commit of the password is running; another HOTP tap meanwhile is ignored.
    @ObservationIgnored private var isCommitting = false
    @ObservationIgnored private var isDeleted = false
    /// The encrypted file the shown password was read from, to tell whether the store changed it.
    @ObservationIgnored private var loadedFile: Data?
    /// The edit form of the password while it is open; the detail doesn't reload under it.
    @ObservationIgnored weak var editor: AnyObject?
    /// The screen with the raw text while it is open; the detail doesn't reload under it.
    @ObservationIgnored weak var rawText: AnyObject?
    /// The password is being decrypted, including the question for its passphrase or PIN.
    @ObservationIgnored private var isLoading = false
    @ObservationIgnored var navigation = Navigation()

    private var settings: Settings { environment.settings }
    private var passwordStore: PasswordStore { environment.passwordStore }

    /// Kept so the password can be reloaded after the store re-created its entities.
    @ObservationIgnored private var path: String
    private(set) var entity: PasswordEntity? {
        didSet {
            if let entity {
                path = entity.path
            }
        }
    }

    private(set) var password: Password?
    private(set) var sections: [Section] = []
    private(set) var numberOfHiddenFields = 0
    private(set) var lastUpdated: String?
    private(set) var revealedFields: Set<Field.ID> = []
    var alert: ActionAlert?
    var keyChoice: KeyChoice?
    var isRequestingYubiKeyPIN = false
    var yubiKeyPIN = ""

    init(
        environment: AppEnvironment,
        entity: PasswordEntity,
        progressPresenter: ProgressPresenting,
        makePassphraseProvider: @escaping () -> PassphraseProvider,
        supportsYubiKey: Bool = YubiKeyCapabilities.supportsNFC,
        yubiKeyDecrypt: @escaping YubiKeyDecrypt = { try await PasswordYubiKeyDecryptor().yubiKeyDecrypt(encryptedData: $0, pin: $1) }
    ) {
        self.environment = environment
        self.entity = entity
        self.path = entity.path
        self.progressPresenter = progressPresenter
        self.usesYubiKey = supportsYubiKey && environment.settings.isYubiKeyEnabled
        self.yubiKeyDecrypt = yubiKeyDecrypt
        self.makePassphraseProvider = makePassphraseProvider
        observeChanges()
    }

    var name: String {
        guard let entity else {
            return ""
        }
        return entity.isSynced ? entity.name : "\(entity.name) ↻"
    }

    var category: String {
        entity?.dirText ?? ""
    }

    /// Decrypts on the first appearance; afterwards tells that the local changes were discarded, if they were.
    func appear() {
        if !hasAppeared {
            hasAppeared = true
            Task { await load() }
        } else if areChangesDiscarded {
            alert = ActionAlert(title: "Notice".localize(), message: "PreviousChangesDiscarded.".localize(), actions: [.ok { [weak self] in self?.navigation.leave() }])
        }
    }

    private var isCovered: Bool {
        editor != nil || rawText != nil
    }

    /// Decrypts with the YubiKey (after asking for its PIN) or with the imported private key. Does nothing while a prompt
    /// for it could not be shown.
    func load() async {
        guard !isLoading, !isCovered, alert == nil, keyChoice == nil else {
            return
        }
        if usesYubiKey {
            requestYubiKeyPIN()
        } else {
            await decrypt()
        }
    }

    func decrypt(keyID: String? = nil) async {
        guard !isLoading else {
            return
        }
        guard let entity else {
            alert = ActionAlert(title: "CannotShowPassword".localize(), message: "PasswordDoesNotExist".localize(), actions: [.ok { [weak self] in self?.navigation.leave() }])
            return
        }
        do {
            let file = fileData()
            let password = try await decryptedPassword(of: entity, keyID: keyID)
            await show(password, from: file)
        } catch let error as AppError {
            if case .pgpPrivateKeyNotFound = error {
                offerKeyChoice(title: "CannotShowPassword".localize(), message: error.localizedDescription) { [weak self] keyID in
                    await self?.decrypt(keyID: keyID)
                }
            } else {
                offerRetry(after: error)
            }
        } catch is CancellationError {
            return
        } catch {
            offerRetry(after: error)
        }
    }

    private func decryptedPassword(of entity: PasswordEntity, keyID: String?) async throws -> Password {
        isLoading = true
        defer { isLoading = false }
        return try await passwordStore.decrypt(passwordEntity: entity, passphraseProvider: makePassphraseProvider(), keyID: keyID)
    }

    func submitYubiKeyPIN() async {
        guard let entity, let encryptedData = yubiKeyEncryptedData else {
            return
        }
        do {
            let decryptedData = try await yubiKeyDecryptedData(from: encryptedData)
            guard let plainText = String(data: decryptedData, encoding: .utf8) else {
                throw AppError.yubiKey(.decipher(message: "Failed to convert plaintext to string."))
            }
            await show(Password(name: entity.name, path: entity.path, plainText: plainText), from: encryptedData)
        } catch let error as AppError {
            showFailure(error)
        } catch {
            showFailure(AppError.yubiKey(.other(message: error.localizedDescription)))
        }
    }

    private func yubiKeyDecryptedData(from encryptedData: Data) async throws -> Data {
        defer { isLoading = false }
        return try await yubiKeyDecrypt(encryptedData, yubiKeyPIN)
    }

    func cancelYubiKeyPIN() {
        isLoading = false
        navigation.leave()
    }

    func isRevealed(_ field: Field) -> Bool {
        revealedFields.contains(field.id)
    }

    func toggleReveal(_ field: Field) {
        if revealedFields.remove(field.id) == nil {
            revealedFields.insert(field.id)
        }
    }

    /// The field's text as shown: concealable fields show dots until revealed.
    func displayedContent(of field: Field) -> String {
        switch field.kind {
        case .password where !isRevealed(field):
            return field.content.isEmpty ? "" : Globals.passwordDots
        case .hotp where !isRevealed(field):
            return Globals.oneTimePasswordDots
        default:
            return field.content
        }
    }

    func copy(_ field: Field) {
        environment.pasteboard.copy(textToCopy: field.content)
    }

    /// Copies the password and opens the field's address.
    func openLink(of field: Field) {
        guard let url = URL(string: Self.webAddress(from: field.content)) else {
            alert = ActionAlert(title: "Error".localize(), message: "CannotFindValidUrl".localize(), actions: [.ok()])
            return
        }
        environment.pasteboard.copy(textToCopy: password?.password)
        navigation.open(url)
    }

    static func webAddress(from address: String) -> String {
        let lowercased = address.lowercased()
        if lowercased.starts(with: "https://") || lowercased.starts(with: "http://") {
            return address
        }
        return "https://\(address)"
    }

    /// Commits the increased counter, then copies the next HOTP; after a failed commit the shown password keeps its
    /// counter, so no code is skipped or handed out twice. If the store changed the file meanwhile, only reloads it.
    func copyNextHOTP() async {
        guard !isCommitting else {
            return
        }
        guard let password, let entity, password.otpType == .hotp else {
            alert = ActionAlert(title: "Error".localize(), message: "GetNextPasswordOfNonHotp.".localize(), actions: [.ok()])
            return
        }
        guard fileData() == loadedFile else {
            await reloadIfFileChanged()
            return
        }
        if await !commitNextHOTP(of: password, entity: entity) {
            await catchUpWithChangedFile()
        }
    }

    /// Returns `false` if nothing was written because the store changed the file while the commit waited for it.
    private func commitNextHOTP(of password: Password, entity: PasswordEntity) async -> Bool {
        let next = Password(name: password.name, path: password.path, plainText: password.plainText)
        let nextCode = next.getNextHotp()
        guard next.changed != 0 else {
            return true
        }
        isCommitting = true
        defer { isCommitting = false }
        do {
            self.entity = try await passwordStore.edit(passwordEntity: entity, password: next, replacing: loadedFile)
            self.password = next
            loadedFile = fileData()
            rebuild()
            if let nextCode {
                environment.pasteboard.copy(textToCopy: nextCode)
            }
            progressPresenter.flashSuccess("PasswordCopied".localize() | "CounterUpdated".localize())
        } catch is FileChangedError {
            return false
        } catch {
            // The counter may have been written before this failed; the next save must not take it for a change by the store.
            loadedFile = fileData()
            progressPresenter.flashError(error.localizedDescription)
        }
        return true
    }

    /// The index may not know yet that the file was deleted.
    private func catchUpWithChangedFile() async {
        if fileData() == nil, !isCovered {
            isDeleted = true
            navigation.leaveToRoot()
        } else {
            await reloadIfFileChanged()
        }
    }

    /// Updates the TOTP and the time left until it expires.
    func refreshOneTimePassword() {
        guard let password, password.otpType == .totp,
              let index = sections.firstIndex(where: { $0.id == Section.oneTimePasswordID }),
              let (title, otp) = password.getOtpStrings() else {
            return
        }
        sections[index] = Section(id: Section.oneTimePasswordID, fields: [title => otp], header: sections[index].header)
    }

    /// Refreshes the TOTP every second until the calling task is cancelled.
    func refreshOneTimePasswordEverySecond() async {
        while true {
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
            refreshOneTimePassword()
        }
    }

    func edit() {
        if let password {
            navigation.edit(password)
        }
    }

    func showRaw() {
        if let password {
            navigation.showRaw(password)
        }
    }

    /// Takes the password from the edit form and saves it if it changed; asks first if that would overwrite a change the
    /// store made meanwhile.
    func saveEdited(_ password: Password) async {
        editor = nil
        self.password = password
        guard password.changed != 0 else {
            await reloadIfFileChanged()
            return
        }
        guard fileData() != loadedFile else {
            await save(password, replacing: loadedFile)
            return
        }
        guard let entity = passwordStore.fetchPasswordEntity(with: path) else {
            refuseToSaveDeletedPassword()
            return
        }
        self.entity = entity
        guard password.isContentChanged else {
            await save(password, replacing: nil)
            return
        }
        askToOverwrite(with: password)
    }

    private func refuseToSaveDeletedPassword() {
        alert = ActionAlert(title: "CannotSave".localize(), message: "PasswordDoesNotExist".localize(), actions: [.ok { [weak self] in self?.navigation.leaveToRoot() }])
    }

    /// Overwrites only the file that is there now; if the store changes it once more, asks again.
    private func askToOverwrite(with password: Password) {
        guard let changedFile = fileData() else {
            refuseToSaveDeletedPassword()
            return
        }
        alert = ActionAlert(
            title: "Overwrite?".localize(),
            message: "PasswordChangedWhileEditing.".localize(),
            actions: [
                .cancel { [weak self] in
                    self?.alert = nil
                    Task { await self?.reloadIfFileChanged() }
                },
                ActionAlert.Action(title: "Overwrite".localize(), role: .destructive) { [weak self] in
                    Task { await self?.save(password, replacing: changedFile) }
                },
            ]
        )
    }

    /// The edit form was closed without changes; catches up with a change the store made meanwhile.
    func editorCancelled() async {
        editor = nil
        await reloadIfFileChanged()
    }

    /// The raw text was closed; catches up with a change the store made meanwhile.
    func rawTextClosed() async {
        rawText = nil
        await reloadIfFileChanged()
    }

    func delete() async {
        editor = nil
        guard let entity else {
            return
        }
        isCommitting = true
        defer { isCommitting = false }
        do {
            try await passwordStore.delete(passwordEntity: entity)
            isDeleted = true
            navigation.leave()
        } catch {
            alert = ActionAlert(title: "Error".localize(), message: error.localizedDescription, actions: [.ok { [weak self] in self?.navigation.leave() }])
        }
    }

    /// Saves the password, then catches up if it was only renamed and the store had changed its content.
    private func save(_ password: Password, replacing expectedFile: Data?, keyID: String? = nil) async {
        await commit(password, replacing: expectedFile, keyID: keyID)
        await reloadIfFileChanged()
    }

    private func commit(_ password: Password, replacing expectedFile: Data?, keyID: String?) async {
        guard let entity else {
            return
        }
        let isContentChanged = password.isContentChanged
        let fileBefore = fileData()
        progressPresenter.show(status: "Saving".localize())
        isCommitting = true
        defer { isCommitting = false }
        do {
            self.entity = try await passwordStore.edit(passwordEntity: entity, password: password, keyID: keyID, replacing: expectedFile)
            self.password = password
            if isContentChanged {
                loadedFile = fileData()
            }
            rebuild()
            progressPresenter.flashSuccess("Success".localize())
            await refreshLastUpdated()
        } catch is FileChangedError {
            progressPresenter.dismiss()
            askToOverwrite(with: password)
        } catch {
            if isContentChanged, fileData() != fileBefore {
                // The edit was written before it failed; the next save must not take it for a change by the store.
                loadedFile = fileData()
                rebuild()
            }
            showSaveFailure(error, of: password, replacing: expectedFile)
        }
    }

    private func showSaveFailure(_ error: Error, of password: Password, replacing expectedFile: Data?) {
        progressPresenter.dismiss()
        if case AppError.pgpPublicKeyNotFound = error {
            offerKeyChoice(title: "Cannot Edit Password", message: error.localizedDescription) { [weak self] keyID in
                await self?.save(password, replacing: expectedFile, keyID: keyID)
            }
        } else {
            alert = ActionAlert(title: "Error".localize(), message: error.localizedDescription, actions: [.ok()])
        }
    }

    /// Shows the password decrypted from `file`, then catches up if the store changed the file during the decryption. A
    /// reload that ends under an open edit form or raw text or during a commit is dropped; closing them catches up.
    private func show(_ password: Password, from file: Data?) async {
        guard self.password == nil || (!isCovered && !isCommitting) else {
            return
        }
        self.password = password
        loadedFile = file
        revealedFields = []
        rebuild()
        await refreshLastUpdated()
        await reloadIfFileChanged()
    }

    private func refreshLastUpdated() async {
        if let password {
            lastUpdated = await passwordStore.getLatestUpdateInfo(path: password.path)
        }
    }

    private func rebuild() {
        guard let password else {
            return
        }
        var main = [AdditionField]()
        if let username = password.username {
            main.append(Constants.USERNAME_KEYWORD => username)
        }
        if let user = password.user {
            main.append(Constants.USER_KEYWORD => user)
        }
        if let login = password.login {
            main.append(Constants.LOGIN_KEYWORD => login)
        }
        main.append(Constants.PASSWORD_KEYWORD => password.password)
        var sections = [Section(id: "main", fields: main)]
        if password.otpType != .none, let (title, otp) = password.getOtpStrings() {
            sections.append(Section(id: Section.oneTimePasswordID, fields: [title => otp], header: "OneTimePassword".localize()))
        }
        let additions = password.getFilteredAdditions(hidingUnknown: settings.isHideUnknownOn, hidingOTP: settings.isHideOTPOn)
        if !additions.isEmpty {
            sections.append(Section(id: "additions", fields: additions, header: "Additions".localize()))
        }
        self.sections = sections
        numberOfHiddenFields = (settings.isHideUnknownOn ? password.numberOfUnknowns : 0) + (settings.isHideOTPOn ? password.numberOfOtpRelated : 0)
    }

    private func requestYubiKeyPIN() {
        guard let entity, let encryptedData = try? Data(contentsOf: entity.fileURL(in: passwordStore.storeURL)) else {
            showFailure(AppError.other(message: "PasswordDoesNotExist"))
            return
        }
        yubiKeyEncryptedData = encryptedData
        yubiKeyPIN = ""
        isLoading = true
        isRequestingYubiKeyPIN = true
    }

    private func showFailure(_ error: AppError) {
        alert = ActionAlert(title: "Error".localize(), message: error.localizedDescription, actions: [.ok { [weak self] in self?.navigation.leave() }])
    }

    private func offerRetry(after error: Error) {
        alert = ActionAlert(
            title: "CannotShowPassword".localize(),
            message: error.localizedDescription,
            actions: [
                .cancel { [weak self] in self?.navigation.leave() },
                ActionAlert.Action(title: "TryAgain".localize()) { [weak self] in
                    Task { await self?.decrypt() }
                },
            ]
        )
    }

    /// Offers to pick one of the imported keys for `retry`; cancelling leaves the detail.
    private func offerKeyChoice(title: String, message: String, retry: @escaping @MainActor (String) async -> Void) {
        alert = ActionAlert(
            title: title,
            message: message,
            actions: [
                .cancel { [weak self] in self?.navigation.leave() },
                ActionAlert.Action(title: "Select Key") { [weak self] in
                    Task { await self?.chooseKey(then: retry) }
                },
            ]
        )
    }

    func chooseKey(then retry: @escaping @MainActor (String) async -> Void) async {
        let keyIDs = await (try? environment.pgpAgent.getShortKeyID()) ?? []
        keyChoice = KeyChoice(
            keyIDs: keyIDs,
            choose: { keyID in Task { await retry(keyID) } },
            cancel: { [weak self] in self?.navigation.leave() }
        )
    }

    private func observeChanges() {
        observations.append(passwordStore.observeEvents { [weak self] event in
            switch event {
            case .updated:
                Task { await self?.reloadIfFileChanged() }
            case .localChangesDiscarded:
                self?.areChangesDiscarded = true
            case .erased, .pushed:
                break
            }
        })
        let center = NotificationCenter.default
        observations.append(center.publisher(for: .passwordDetailDisplaySettingChanged).sink { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else {
                    return
                }
                Task { await self.load() }
            }
        })
        // A shortcut can change the store in the background.
        observations.append(center.publisher(for: UIApplication.willEnterForegroundNotification).sink { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else {
                    return
                }
                Task { await self.reloadAfterPossibleUpdate() }
            }
        })
    }

    /// After the store changed, for example by a sync that runs in the app: fetches the entity again and decrypts again
    /// if the password's file changed. Commits of the detail itself, a running decryption, the screens opened from it and
    /// open alerts are left alone.
    func reloadIfFileChanged() async {
        guard password != nil, !isLoading, !isCovered, alert == nil, keyChoice == nil, !isCommitting, !isDeleted else {
            return
        }
        guard let entity = passwordStore.fetchPasswordEntity(with: path) else {
            navigation.leaveToRoot()
            return
        }
        self.entity = entity
        if fileData() != loadedFile {
            await load()
        }
    }

    private func fileData() -> Data? {
        try? Data(contentsOf: passwordStore.storeURL.appendingPathComponent(path))
    }

    /// Fetches the entity again, since the store re-creates all entities when it updates. Closing the edit form or the raw
    /// text catches up instead while one is open.
    func reloadAfterPossibleUpdate() async {
        if usesYubiKey, !isRequestingYubiKeyPIN {
            isLoading = false // an NFC session ends in the background, sometimes without an answer
        }
        guard !isCovered else {
            return
        }
        entity = passwordStore.fetchPasswordEntity(with: path)
        if entity == nil {
            navigation.leaveToRoot()
        } else {
            await load()
        }
    }
}

private extension Password {
    var isContentChanged: Bool {
        changed & PasswordChange.content.rawValue != 0
    }
}

struct PasswordDetailView: View {
    @Bindable var model: PasswordDetailModel
    @State private var width: CGFloat = 0
    @State private var safeAreaInsets = EdgeInsets()
    @ScaledMetric private var readableWidth: CGFloat = 672

    var body: some View {
        List {
            if model.password != nil {
                SwiftUI.Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.name)
                            .font(.headline)
                        Text(model.category)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .contain)
                }
                ForEach(model.sections) { section in
                    SwiftUI.Section {
                        ForEach(section.fields) { field in
                            PasswordFieldRow(field: field, model: model)
                        }
                    } header: {
                        if let header = section.header {
                            Text(header)
                        }
                    }
                }
                SwiftUI.Section {
                    Button(action: model.showRaw) {
                        HStack {
                            Text("ShowRaw".localize())
                                .foregroundStyle(Color.primary)
                            Spacer()
                            if model.numberOfHiddenFields > 0 {
                                Text("HiddenFields(%d)".localize(model.numberOfHiddenFields))
                                    .foregroundStyle(.gray)
                            }
                        }
                    }
                } footer: {
                    if let lastUpdated = model.lastUpdated {
                        Text("LastUpdated".localize(lastUpdated))
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.leading, margin(besides: safeAreaInsets.leading), for: .scrollContent)
        .contentMargins(.trailing, margin(besides: safeAreaInsets.trailing), for: .scrollContent)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { safeAreaInsets = $0 }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit".localize(), action: model.edit)
                    .disabled(model.password == nil)
            }
        }
        .onAppear(perform: model.appear)
        .task { await model.refreshOneTimePasswordEverySecond() }
        .actionAlert($model.alert)
        .keyChoice($model.keyChoice)
        .alert("YubiKey PIN", isPresented: $model.isRequestingYubiKeyPIN) {
            SecureField("", text: $model.yubiKeyPIN)
            Button("Cancel".localize(), role: .cancel, action: model.cancelYubiKeyPIN)
            Button("Ok".localize()) {
                Task { await model.submitYubiKeyPIN() }
            }
        } message: {
            Text("Verify YubiKey OpenPGP PIN.")
        }
    }

    /// Centers the fields at a readable width on wide screens; `nil` keeps the list's own margin. A list measures its
    /// margins from the screen's edge, not from the safe area.
    private func margin(besides safeAreaInset: CGFloat) -> CGFloat? {
        width > readableWidth + 40 ? safeAreaInset + (width - readableWidth) / 2 : nil
    }
}

/// A field of the password: tapping it offers copying and the field's other actions.
private struct PasswordFieldRow: View {
    let field: PasswordDetailModel.Field
    let model: PasswordDetailModel

    var body: some View {
        HStack {
            Menu {
                actions
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(field.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    content
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .foregroundStyle(Color.primary)
            accessories
        }
        .buttonStyle(.borderless)
    }

    @ViewBuilder private var actions: some View {
        Button("Copy".localize()) { model.copy(field) }
        if field.isConcealable {
            Button((model.isRevealed(field) ? "Conceal" : "Reveal").localize()) { model.toggleReveal(field) }
        }
        if field.kind == .hotp {
            Button("NextPassword".localize()) {
                Task { await model.copyNextHOTP() }
            }
        }
        if field.kind == .url {
            Button("CopyAndOpen".localize()) { model.openLink(of: field) }
        }
    }

    @ViewBuilder private var accessories: some View {
        Group {
            if field.kind == .hotp {
                Button {
                    Task { await model.copyNextHOTP() }
                } label: {
                    Image(.refresh)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 20, height: 20)
                        .frame(width: 29, height: 36)
                        .contentShape(Rectangle())
                }
                .padding(.vertical, -2) // keeps the row as high as its text
                .accessibilityLabel("NextPassword".localize())
            }
            if field.isConcealable, !field.content.isEmpty {
                Button {
                    model.toggleReveal(field)
                } label: {
                    Image(model.isRevealed(field) ? .invisible : .visible)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 21, height: 13)
                        .frame(width: 29, height: 36)
                        .contentShape(Rectangle())
                }
                .padding(.vertical, -2) // keeps the row as high as its text
                .accessibilityLabel((model.isRevealed(field) ? "Conceal" : "Reveal").localize())
                .accessibilityIdentifier("toggleReveal")
            }
        }
    }

    @ViewBuilder private var content: some View {
        let text = model.displayedContent(of: field)
        switch field.kind {
        case .password where model.isRevealed(field):
            Text(Self.colored(text))
                .font(Self.passwordFont)
        case .hotp, .password:
            Text(text)
                .font(Self.passwordFont)
        default:
            Text(text)
        }
    }

    private static let passwordFont = Globals.passwordFont.map { Font($0 as CTFont) } ?? .body.monospaced()

    /// The password in the colors of `Utils.attributedPassword`: digits red, symbols blue.
    private static func colored(_ password: String) -> AttributedString {
        guard var colored = try? AttributedString(Utils.attributedPassword(plainPassword: password), including: \.uiKit) else {
            return AttributedString(password)
        }
        for run in colored.runs {
            if let color = run.uiKit.foregroundColor {
                colored[run.range].swiftUI.foregroundColor = Color(uiColor: color)
            }
        }
        return colored
    }
}

/// The decrypted text as it is stored.
struct RawPasswordView: View {
    let password: Password
    let onBack: () -> Void

    var body: some View {
        ScrollView {
            Text(password.plainText)
                .font(.custom("Courier", size: 14))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle(password.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Back".localize(), action: onBack)
            }
        }
    }
}
