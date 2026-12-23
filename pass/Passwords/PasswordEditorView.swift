//
//  PasswordEditorView.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Observation
import PassCore
import PassServices
import PassStorage
import PassUI
import SwiftUI
import UIKit

/// The add and edit form of a password: its name, the password with the generator, the additional lines and scanned OTP
/// codes.
@MainActor
@Observable
final class PasswordEditorModel {
    enum Result {
        case cancel
        case save(Password)
        case delete
    }

    @ObservationIgnored private let environment: AppEnvironment
    @ObservationIgnored private let editedPassword: Password?
    @ObservationIgnored var onFinish: (Result) -> Void = { _ in }
    @ObservationIgnored var scanOTPQRCode: () -> Void = {}
    /// The form ends once: a second tap on Save, Cancel or Delete while it closes does nothing.
    @ObservationIgnored private var isFinished = false

    var name: String
    var password: String
    var additions: String
    var showsGeneratorSettings = false
    private(set) var generator: PasswordGenerator
    var alert: ActionAlert?

    /// Edits `password`, or adds a new password whose name starts with `namePrefix`.
    init(environment: AppEnvironment, editing password: Password? = nil, namePrefix: String = "") {
        self.environment = environment
        self.editedPassword = password
        self.name = password?.namePath ?? namePrefix
        self.password = password?.password ?? ""
        self.additions = password?.additionsPlainText ?? ""
        self.generator = environment.settings.passwordGenerator
    }

    var isEditing: Bool {
        editedPassword != nil
    }

    var title: String {
        (isEditing ? "EditPassword" : "AddPassword").localize()
    }

    // MARK: - Generator

    var flavor: PasswordGeneratorFlavor {
        get { generator.flavor }
        set {
            guard newValue != generator.flavor else {
                return
            }
            generator.flavor = newValue
            generate()
        }
    }

    var lengthLimits: LengthLimits {
        generator.flavor.lengthLimits
    }

    var length: Int {
        get { generator.limitedLength }
        set {
            guard newValue != generator.length else {
                return
            }
            generator.length = newValue
            generate()
        }
    }

    /// Only group counts that split a random password evenly are taken.
    var groups: Int {
        get { generator.groups }
        set {
            guard newValue != generator.groups, generator.isAcceptable(groups: newValue) else {
                return
            }
            generator.groups = newValue
            generate()
        }
    }

    var useDigits: Bool {
        get { generator.useDigits }
        set {
            generator.useDigits = newValue
            generate()
        }
    }

    var varyCases: Bool {
        get { generator.varyCases }
        set {
            generator.varyCases = newValue
            generate()
        }
    }

    var useSpecialSymbols: Bool {
        get { generator.useSpecialSymbols }
        set {
            generator.useSpecialSymbols = newValue
            generate()
        }
    }

    /// Generates a password; asks first when the current one looks like an OTP setting.
    func generate() {
        guard Constants.isOtpRelated(line: password) else {
            generateNow()
            return
        }
        alert = ActionAlert(
            title: "Overwrite?".localize(),
            message: "OverwriteOtpConfiguration?".localize(),
            actions: [
                ActionAlert.Action(title: "Yes".localize(), role: .destructive) { [weak self] in self?.generateNow() },
                .cancel(),
            ]
        )
    }

    func toggleGeneratorSettings() {
        showsGeneratorSettings.toggle()
    }

    func passwordEditingBegan() {
        showsGeneratorSettings = true
    }

    /// Keeps the generator settings for the next password.
    func saveGeneratorSettings() {
        environment.settings.passwordGenerator = generator
    }

    private func generateNow() {
        showsGeneratorSettings = true
        password = generator.generate()
    }

    // MARK: - OTP codes

    static func checkScannedOTP(_ line: String) -> (accepted: Bool, message: String) {
        if let url = URL(string: line), OTPToken(url: url) != nil {
            return (true, "ValidTokenUrl".localize())
        }
        return (false, "InvalidTokenUrl".localize())
    }

    func insertScannedOTP(_ otpauth: String) {
        let current = additions.trimmed
        additions = current.isEmpty ? otpauth : current + "\n" + otpauth
    }

    // MARK: - Saving

    var plainText: String {
        var plainText = password
        if !additions.isEmpty {
            plainText.append("\n")
            plainText.append(additions)
        }
        if !plainText.trimmingCharacters(in: .whitespaces).hasSuffix("\n") {
            plainText.append("\n")
        }
        return plainText
    }

    /// The password's name and its file path in the store.
    func namePath() -> (name: String, path: String) {
        guard let encodedName = name.stringByAddingPercentEncodingForRFC3986(), let url = URL(string: encodedName) else {
            return ("", "")
        }
        return (url.lastPathComponent, url.appendingPathExtension("gpg").path)
    }

    /// Why the name can't be saved, if it can't.
    func nameProblem() -> String? {
        guard !name.isEmpty else {
            return "FillInName.".localize()
        }
        guard !name.hasPrefix("/") else {
            return "RemovePrefix.".localize()
        }
        guard let path = name.stringByAddingPercentEncodingForRFC3986(), var passwordURL = URL(string: path) else {
            return "PasswordNameInvalid.".localize()
        }
        // Be consistent with how PasswordStore parses the file names.
        var previousPathLength = Int.max
        while passwordURL.path != "." {
            passwordURL = passwordURL.deletingLastPathComponent()
            if passwordURL.path != ".", passwordURL.path.count >= previousPathLength {
                return "CannotParseFilename.".localize()
            }
            previousPathLength = passwordURL.path.count
        }
        return nil
    }

    func save() {
        guard !isFinished else {
            return
        }
        if !isEditing, !environment.pgpAgent.isPrepared {
            alert = ActionAlert(title: "CannotAddPassword".localize(), message: "PgpKeyNotSet.".localize(), actions: [.ok()])
            return
        }
        if let problem = nameProblem() {
            alert = ActionAlert(title: "CannotSave".localize(), message: problem, actions: [.ok()])
            return
        }
        let (name, path) = namePath()
        let plainText = plainText
        guard let editedPassword else {
            finish(.save(Password(name: name, path: path, plainText: plainText)))
            return
        }
        if editedPassword.plainText != plainText || editedPassword.path != path {
            editedPassword.updatePassword(name: name, path: path, plainText: plainText)
        }
        finish(.save(editedPassword))
    }

    func cancel() {
        finish(.cancel)
    }

    func requestDeletion() {
        alert = ActionAlert(
            title: "DeletePassword?".localize(),
            actions: [
                ActionAlert.Action(title: "Delete".localize(), role: .destructive) { [weak self] in self?.finish(.delete) },
                .cancel(),
            ]
        )
    }

    private func finish(_ result: Result) {
        guard !isFinished else {
            return
        }
        isFinished = true
        onFinish(result)
    }
}

struct PasswordEditorView: View {
    @Bindable var model: PasswordEditorModel

    var body: some View {
        Form {
            Section("Name".localize()) {
                TextField("", text: $model.name)
                    .autocorrectionDisabled()
            }
            PasswordSection(model: model)
            Section {
                TextEditor(text: $model.additions)
                    .autocorrectionDisabled()
                    .frame(minHeight: 150)
            } header: {
                Text("Additions".localize())
            } footer: {
                Text("UseKeyValueFormat.".localize())
            }
            Section {
                Button(action: model.scanOTPQRCode) {
                    HStack {
                        Text("AddOneTimePassword".localize())
                            .foregroundStyle(Color.primary)
                        Spacer()
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
            }
            if model.isEditing {
                Section {
                    Button("DeletePassword".localize(), role: .destructive, action: model.requestDeletion)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(model.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel".localize(), action: model.cancel)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save".localize(), action: model.save)
            }
        }
        .onDisappear(perform: model.saveGeneratorSettings)
        .actionAlert($model.alert)
    }
}

/// The password, the buttons to generate one and the generator settings.
private struct PasswordSection: View {
    @Bindable var model: PasswordEditorModel

    var body: some View {
        Section("Password".localize()) {
            HStack {
                PasswordTextField(text: $model.password, onBeginEditing: model.passwordEditingBegan)
                Button(action: model.generate) {
                    Image(.refresh)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 25, height: 25) // the 2x image is larger, 32 pt
                }
                .accessibilityLabel("GeneratePassword".localize())
                Button(action: model.toggleGeneratorSettings) {
                    Image(.horizontalSettings)
                }
                .accessibilityLabel("PasswordGeneratorSettings".localize())
            }
            .buttonStyle(.borderless)
            if model.showsGeneratorSettings {
                GeneratorSettings(model: model)
            }
        }
    }
}

/// The flavor, length and characters of generated passwords.
private struct GeneratorSettings: View {
    @Bindable var model: PasswordEditorModel

    var body: some View {
        Group {
            HStack {
                Text("PasswordGeneratorFlavor".localize())
                Spacer()
                Picker("PasswordGeneratorFlavor".localize(), selection: $model.flavor) {
                    ForEach(PasswordGeneratorFlavor.allCases, id: \.self) { flavor in
                        Text(flavor.localized).tag(flavor)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            GeneratorSlider(title: "Length".localize(), value: $model.length, limits: model.lengthLimits)
            Toggle("Digits".localize(), isOn: $model.useDigits)
            Toggle("VaryCases".localize(), isOn: $model.varyCases)
            Toggle("SpecialSymbols".localize(), isOn: $model.useSpecialSymbols)
            if model.flavor == .random {
                GeneratorSlider(title: "Groups".localize(), value: $model.groups, limits: (min: 0, max: 6))
            }
        }
        .font(.footnote)
        .padding(.leading)
    }
}

private struct GeneratorSlider: View {
    let title: String
    @Binding var value: Int
    let limits: LengthLimits

    var body: some View {
        HStack {
            Text(title)
            Slider(
                value: Binding(get: { Double(value) }, set: { value = Int($0) }),
                in: Double(limits.min) ... Double(limits.max),
                step: 1
            )
            .accessibilityLabel(title)
            Text("\(value)")
                .monospacedDigit()
                .frame(minWidth: 24, alignment: .trailing)
        }
    }
}

/// A text field that colors the digits and symbols of the password as it is typed.
private struct PasswordTextField: UIViewRepresentable {
    @Binding var text: String
    let onBeginEditing: () -> Void

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.font = Globals.passwordFont
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.smartDashesType = .no
        field.smartQuotesType = .no
        field.smartInsertDeleteType = .no
        field.keyboardType = .asciiCapable
        field.keyboardAppearance = .alert
        field.textContentType = .password
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.textChanged), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        if field.text != text {
            field.attributedText = Utils.attributedPassword(plainPassword: text)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: PasswordTextField

        init(parent: PasswordTextField) {
            self.parent = parent
        }

        @objc
        func textChanged(_ field: UITextField) {
            let text = field.text ?? ""
            field.attributedText = Utils.attributedPassword(plainPassword: text)
            parent.text = text
        }

        func textFieldDidBeginEditing(_: UITextField) {
            parent.onBeginEditing()
        }
    }
}
