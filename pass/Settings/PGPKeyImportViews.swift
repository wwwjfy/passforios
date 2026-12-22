//
//  PGPKeyImportViews.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Observation
import PassCore
import PassServices
import PassStorage
import SwiftUI
import UniformTypeIdentifiers

/// Downloads the PGP keys from two URLs.
@MainActor
@Observable
final class PGPKeyURLImportModel: PGPKeyImporter, SaveReporting {
    static let keySource = KeySource.url
    static let label = "DownloadFromUrl".localize()

    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private let readKey: (URL) async throws -> String
    @ObservationIgnored var onSave: (() -> Void)?

    var publicKeyURL: String
    var privateKeyURL: String
    var alert: MessageAlert?

    init(environment: AppEnvironment, readKey: @escaping (URL) async throws -> String = KeyFileManager.readKey(from:)) {
        self.settings = environment.settings
        self.readKey = readKey
        self.publicKeyURL = environment.settings.pgpPublicKeyURL?.absoluteString ?? ""
        self.privateKeyURL = environment.settings.pgpPrivateKeyURL?.absoluteString ?? ""
    }

    /// A YubiKey holds the private key, so no private key URL is needed then.
    private var needsPrivateKey: Bool {
        !settings.isYubiKeyEnabled
    }

    func save() {
        onSave?()
    }

    func isReadyToUse() -> Bool {
        for text in needsPrivateKey ? [publicKeyURL, privateKeyURL] : [publicKeyURL] {
            if let failure = Self.failure(validating: text) {
                alert = failure
                return false
            }
        }
        return true
    }

    func readKeys() async throws -> (publicKey: String, privateKey: String?) {
        guard let publicKeyURL = Self.url(publicKeyURL) else {
            throw AppError.keyImport
        }
        var privateKey: String?
        if needsPrivateKey, let privateKeyURL = Self.url(privateKeyURL) {
            settings.pgpPrivateKeyURL = privateKeyURL
            privateKey = try await readKey(privateKeyURL)
        }
        settings.pgpPublicKeyURL = publicKeyURL
        return try await (readKey(publicKeyURL), privateKey)
    }

    var reminderAfterImport: MessageAlert? {
        MessageAlert(title: "RememberToRemoveKey".localize(), message: "RememberToRemoveKeyFromServer.".localize())
    }

    static func failure(validating text: String) -> MessageAlert? {
        guard let url = URL(string: text) else {
            return MessageAlert(title: "CannotSavePgpKey".localize(), message: "SetPgpKeyUrlsFirst.".localize())
        }
        guard url.scheme == "https" || url.scheme == "http" else {
            return MessageAlert(title: "CannotSavePgpKey".localize(), message: "UseEitherHttpsOrHttp.".localize())
        }
        return nil
    }

    private static func url(_ text: String) -> URL? {
        failure(validating: text) == nil ? URL(string: text) : nil
    }
}

struct PGPKeyURLImportView: View {
    private enum Field {
        case publicKey, privateKey
    }

    @Bindable var model: PGPKeyURLImportModel
    @FocusState private var focus: Field?

    var body: some View {
        List {
            KeyImportExplanation(title: "AsciiArmorKeys".localize(), explanation: "GpgAsciiArmorServerExplanation.")
            LabeledContent("PublicKeyUrl".localize()) {
                TextField("PublicKeyUrl".localize(), text: $model.publicKeyURL)
                    .focused($focus, equals: .publicKey)
                    .submitLabel(.next)
                    .onSubmit { focus = .privateKey }
            }
            LabeledContent("PrivateKeyUrl".localize()) {
                TextField("PrivateKeyUrl".localize(), text: $model.privateKeyURL)
                    .focused($focus, equals: .privateKey)
                    .submitLabel(.done)
            }
        }
        .keyboardType(.URL)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .keyImportForm(title: "PgpKey".localize(), saveTitle: "Save".localize(), save: model.save, alert: $model.alert)
    }
}

/// Takes the PGP keys pasted or scanned from QR codes.
@MainActor
@Observable
final class PGPKeyArmorImportModel: PGPKeyImporter, SaveReporting {
    static let keySource = KeySource.armor
    static let label = "AsciiArmorEncryptedKey".localize()

    @ObservationIgnored private let settings: Settings
    @ObservationIgnored let pasteWatcher: PastedKeyWatcher
    @ObservationIgnored var onSave: (() -> Void)?
    /// Opens the QR code scanner for a key.
    @ObservationIgnored var scanQRCode: ((ScannableKeyType) -> Void)?

    var publicKey = ""
    var privateKey = ""
    var alert: MessageAlert?

    init(environment: AppEnvironment) {
        self.settings = environment.settings
        self.pasteWatcher = PastedKeyWatcher(pasteboard: environment.pasteboard)
    }

    func save() {
        onSave?()
    }

    func isReadyToUse() -> Bool {
        guard !publicKey.isEmpty else {
            alert = MessageAlert(title: "CannotSave".localize(), message: "SetPublicKey.".localize())
            return false
        }
        guard settings.isYubiKeyEnabled || !privateKey.isEmpty else {
            alert = MessageAlert(title: "CannotSave".localize(), message: "SetPrivateKey.".localize())
            return false
        }
        return true
    }

    func readKeys() -> (publicKey: String, privateKey: String?) {
        (publicKey, privateKey)
    }

    /// Appends a key scanned from QR codes to its field.
    func scanned(_ key: String, as keyType: ScannableKeyType) {
        switch keyType {
        case .pgpPublic:
            publicKey += key
        case .pgpPrivate:
            privateKey += key
        case .sshPrivate:
            break
        }
    }
}

struct PGPKeyArmorImportView: View {
    @Bindable var model: PGPKeyArmorImportModel

    var body: some View {
        List {
            SwiftUI.Section {
                KeyImportExplanation(title: "AsciiArmorKeys".localize(), explanation: "GpgAsciiArmorCopyExplanation.")
            }
            SwiftUI.Section("AsciiArmorPublicKey".localize()) {
                ArmoredKeyEditor(text: watched(\.publicKey))
                DisclosureRow(title: "ScanPublicKeyQrCodes".localize()) { model.scanQRCode?(.pgpPublic) }
            }
            SwiftUI.Section("AsciiArmorPrivateKey".localize()) {
                ArmoredKeyEditor(text: watched(\.privateKey))
                DisclosureRow(title: "ScanPrivateKeyQrCodes".localize()) { model.scanQRCode?(.pgpPrivate) }
            }
        }
        .keyImportForm(title: "PgpKey".localize(), saveTitle: "Save".localize(), save: model.save, alert: $model.alert)
    }

    private func watched(_ key: ReferenceWritableKeyPath<PGPKeyArmorImportModel, String>) -> Binding<String> {
        Binding(
            get: { model[keyPath: key] },
            set: { text in
                model.pasteWatcher.textChanged(from: model[keyPath: key], to: text)
                model[keyPath: key] = text
            }
        )
    }
}

/// Reads the PGP keys from files picked in the document picker.
@MainActor
@Observable
final class PGPKeyFileImportModel: PGPKeyImporter, SaveReporting {
    enum Key {
        case `public`, `private`
    }

    static let keySource = KeySource.file
    static let label = "LoadFromFiles".localize()

    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private let readFile: (URL) throws -> String
    @ObservationIgnored var onSave: (() -> Void)?

    private(set) var publicKey: String?
    private(set) var privateKey: String?
    private(set) var publicKeyFileName: String?
    private(set) var privateKeyFileName: String?
    private(set) var picking: Key?
    var showsFilePicker = false
    var alert: MessageAlert?

    init(environment: AppEnvironment, readFile: @escaping (URL) throws -> String = KeyFile.read(at:)) {
        self.settings = environment.settings
        self.readFile = readFile
    }

    func pick(_ key: Key) {
        picking = key
        showsFilePicker = true
    }

    func picked(_ result: Result<URL, Error>) {
        guard let key = picking else {
            return
        }
        switch result {
        case let .success(url):
            let fileName = url.lastPathComponent
            do {
                let content = try readFile(url)
                switch key {
                case .public:
                    publicKey = content
                    publicKeyFileName = fileName
                case .private:
                    privateKey = content
                    privateKeyFileName = fileName
                }
            } catch {
                alert = KeyFile.importFailure(fileName: fileName, error: error)
            }
        case let .failure(error):
            alert = .error(error)
        }
    }

    func save() {
        onSave?()
    }

    func isReadyToUse() -> Bool {
        guard publicKey != nil, settings.isYubiKeyEnabled || privateKey != nil else {
            alert = MessageAlert(title: "CannotSavePgpKey".localize(), message: "KeyFileNotSet.".localize())
            return false
        }
        return true
    }

    func readKeys() throws -> (publicKey: String, privateKey: String?) {
        guard let publicKey else {
            throw AppError.keyImport
        }
        return (publicKey, privateKey)
    }

    var reminderAfterImport: MessageAlert? {
        MessageAlert(title: "RememberToRemoveKey".localize(), message: "RememberToRemoveKeyFromLocation.".localize())
    }
}

struct PGPKeyFileImportView: View {
    @Bindable var model: PGPKeyFileImportModel

    var body: some View {
        List {
            SwiftUI.Section {
                KeyImportExplanation(title: "ImportKeysFromFiles".localize(), explanation: "GpgAsciiArmorFileExplanation.")
            }
            SwiftUI.Section("PublicKey".localize()) {
                KeyFileRow(fileName: model.publicKeyFileName) { model.pick(.public) }
            }
            SwiftUI.Section("PrivateKey".localize()) {
                KeyFileRow(fileName: model.privateKeyFileName) { model.pick(.private) }
            }
        }
        .fileImporter(isPresented: $model.showsFilePicker, allowedContentTypes: [.item], onCompletion: model.picked)
        .keyImportForm(title: "PgpKey".localize(), saveTitle: "Save".localize(), save: model.save, alert: $model.alert)
    }
}

extension View {
    /// The title, the Save button and the alerts of a key import form.
    func keyImportForm(title: String, saveTitle: String, save: @escaping () -> Void, alert: Binding<MessageAlert?>) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(saveTitle, action: save)
                }
            }
            .messageAlert(alert)
    }
}
