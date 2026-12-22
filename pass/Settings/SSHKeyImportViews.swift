//
//  SSHKeyImportViews.swift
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

/// Downloads the SSH private key from a URL.
@MainActor
@Observable
final class SSHKeyURLImportModel: SSHKeyImporter, SaveReporting {
    static let keySource = KeySource.url
    static let label = "DownloadFromUrl".localize()

    @ObservationIgnored private let environment: AppEnvironment
    @ObservationIgnored var onSave: (() -> Void)?

    var privateKeyURL: String
    var confirmsHTTP = false
    var alert: MessageAlert?
    private var acceptedURL: URL?

    init(environment: AppEnvironment) {
        self.environment = environment
        self.privateKeyURL = environment.settings.gitSSHPrivateKeyURL?.absoluteString ?? ""
    }

    /// Asks before using plain HTTP.
    func save() {
        guard let url = URL(string: privateKeyURL) else {
            alert = MessageAlert(title: "CannotSave".localize(), message: "SetPrivateKeyUrl.".localize())
            return
        }
        if url.scheme?.lowercased() == "http" {
            confirmsHTTP = true
            return
        }
        accept(url)
    }

    func useHTTP() {
        URL(string: privateKeyURL).map(accept)
    }

    private func accept(_ url: URL) {
        acceptedURL = url
        onSave?()
    }

    func isReadyToUse() -> Bool {
        guard let url = acceptedURL else {
            alert = MessageAlert(title: "CannotSave".localize(), message: "SetPrivateKeyUrl.".localize())
            return false
        }
        guard url.scheme == "https" || url.scheme == "http" else {
            alert = MessageAlert(title: "CannotSave".localize(), message: "UseEitherHttpsOrHttp.".localize())
            return false
        }
        return true
    }

    func importKeys() async throws {
        guard let acceptedURL else {
            throw AppError.keyImport
        }
        environment.settings.gitSSHPrivateKeyURL = acceptedURL
        try await environment.keyFileManager(for: SSHKey.PRIVATE).importKey(from: acceptedURL)
    }
}

struct SSHKeyURLImportView: View {
    @Bindable var model: SSHKeyURLImportModel

    var body: some View {
        List {
            KeyImportExplanation(title: "AsciiArmorKeys".localize(), explanation: "SshAsciiArmorServerExplanation.")
            LabeledContent("PrivateKeyUrl".localize()) {
                TextField("PrivateKeyUrl".localize(), text: $model.privateKeyURL)
                    .keyboardType(.URL)
                    .submitLabel(.done)
            }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .alert("HttpNotSecure".localize(), isPresented: $model.confirmsHTTP) {
            Button("No".localize(), role: .cancel) {}
            Button("Yes".localize(), role: .destructive, action: model.useHTTP)
        } message: {
            Text("ReallyUseHttp?".localize())
        }
        .keyImportForm(title: "SshKey".localize(), saveTitle: "Done".localize(), save: model.save, alert: $model.alert)
    }
}

/// Takes the SSH private key pasted or scanned from QR codes.
@MainActor
@Observable
final class SSHKeyArmorImportModel: SSHKeyImporter, SaveReporting {
    static let keySource = KeySource.armor
    static let label = "AsciiArmorEncryptedKey".localize()

    @ObservationIgnored private let environment: AppEnvironment
    @ObservationIgnored let pasteWatcher: PastedKeyWatcher
    @ObservationIgnored var onSave: (() -> Void)?
    /// Opens the QR code scanner for the private key.
    @ObservationIgnored var scanQRCode: (() -> Void)?

    var privateKey = ""
    var alert: MessageAlert?

    init(environment: AppEnvironment) {
        self.environment = environment
        self.pasteWatcher = PastedKeyWatcher(pasteboard: environment.pasteboard)
    }

    func save() {
        onSave?()
    }

    func isReadyToUse() -> Bool {
        guard !privateKey.isEmpty else {
            alert = MessageAlert(title: "CannotSave".localize(), message: "SetPrivateKey.".localize())
            return false
        }
        return true
    }

    func importKeys() throws {
        try environment.keyFileManager(for: SSHKey.PRIVATE).importKey(from: privateKey)
    }
}

struct SSHKeyArmorImportView: View {
    @Bindable var model: SSHKeyArmorImportModel

    var body: some View {
        List {
            SwiftUI.Section {
                KeyImportExplanation(title: "AsciiArmorKeys".localize(), explanation: "SshAsciiArmorCopyExplanation.")
            }
            SwiftUI.Section("AsciiArmorPrivateKey".localize()) {
                ArmoredKeyEditor(text: Binding(
                    get: { model.privateKey },
                    set: { text in
                        model.pasteWatcher.textChanged(from: model.privateKey, to: text)
                        model.privateKey = text
                    }
                ))
                DisclosureRow(title: "ScanPrivateKeyQrCodes".localize()) { model.scanQRCode?() }
            }
        }
        .keyImportForm(title: "SshKey".localize(), saveTitle: "Done".localize(), save: model.save, alert: $model.alert)
    }
}

/// Reads the SSH private key from a file picked in the document picker.
@MainActor
@Observable
final class SSHKeyFileImportModel: SSHKeyImporter, SaveReporting {
    static let keySource = KeySource.file
    static let label = "LoadFromFiles".localize()

    @ObservationIgnored private let environment: AppEnvironment
    @ObservationIgnored private let readFile: (URL) throws -> String
    @ObservationIgnored var onSave: (() -> Void)?

    private(set) var privateKey: String?
    private(set) var fileName: String?
    var showsFilePicker = false
    var alert: MessageAlert?

    init(environment: AppEnvironment, readFile: @escaping (URL) throws -> String = KeyFile.read(at:)) {
        self.environment = environment
        self.readFile = readFile
    }

    func picked(_ result: Result<URL, Error>) {
        switch result {
        case let .success(url):
            do {
                privateKey = try readFile(url)
                fileName = url.lastPathComponent
            } catch {
                alert = KeyFile.importFailure(fileName: url.lastPathComponent, error: error)
            }
        case let .failure(error):
            alert = .error(error)
        }
    }

    func save() {
        onSave?()
    }

    func isReadyToUse() -> Bool {
        guard privateKey != nil else {
            alert = MessageAlert(title: "CannotSave".localize(), message: "SetPrivateKeyUrl.".localize())
            return false
        }
        return true
    }

    func importKeys() throws {
        guard let privateKey else {
            return
        }
        try environment.keyFileManager(for: SSHKey.PRIVATE).importKey(from: privateKey)
    }
}

struct SSHKeyFileImportView: View {
    @Bindable var model: SSHKeyFileImportModel

    var body: some View {
        List {
            SwiftUI.Section {
                KeyImportExplanation(title: "AsciiArmorKeys".localize(), explanation: "SshAsciiArmorFileExplanation.")
            }
            SwiftUI.Section("PrivateKey".localize()) {
                KeyFileRow(fileName: model.fileName) { model.showsFilePicker = true }
            }
        }
        .fileImporter(isPresented: $model.showsFilePicker, allowedContentTypes: [.data], onCompletion: model.picked)
        .keyImportForm(title: "SshKey".localize(), saveTitle: "Done".localize(), save: model.save, alert: $model.alert)
    }
}
