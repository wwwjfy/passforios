//
//  KeyImportRows.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassServices
import SwiftUI
import UIKit

/// The heading of a key import form: a title and an explanation in which lines starting with two spaces are code.
struct KeyImportExplanation: View {
    let title: String
    /// Localization key of the explanation.
    let explanation: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
            Text(Self.highlightingCode(in: explanation.localize()))
                .font(.footnote)
        }
        .padding(.vertical, 4)
    }

    static func highlightingCode(in text: String) -> AttributedString {
        var formatted = AttributedString()
        for (index, line) in text.splitByNewline().enumerated() {
            if index > 0 {
                formatted.append(AttributedString("\n"))
            }
            var part = AttributedString(line)
            if line.starts(with: "  ") {
                part.font = .custom("Menlo-Regular", size: 12)
            }
            formatted.append(part)
        }
        return formatted
    }
}

/// A text editor for an ASCII-armored key.
struct ArmoredKeyEditor: View {
    @Binding var text: String

    var body: some View {
        TextEditor(text: $text)
            .font(.custom("Menlo-Regular", size: 8.5))
            .foregroundStyle(Color(white: 0.33))
            .frame(height: 138)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
    }
}

/// A row that opens the file picker for a key; shows the picked file's name.
struct KeyFileRow: View {
    let fileName: String?
    let action: () -> Void

    var body: some View {
        DisclosureRow(title: fileName ?? "SelectFile".localize(), action: action)
    }
}

/// Copies text pasted into a key field again through the app's pasteboard, which clears it after 45 seconds.
@MainActor
struct PastedKeyWatcher {
    let pasteboard: Pasteboard
    var generalPasteboardString: @MainActor () -> String? = { UIPasteboard.general.string }

    func textChanged(from old: String, to new: String) {
        guard let inserted = Self.insertedText(from: old, to: new), inserted == generalPasteboardString() else {
            return
        }
        pasteboard.copy(textToCopy: inserted)
    }

    /// The text that changing `old` to `new` inserted, when more than one character came in at once (a paste). Single
    /// characters are typed, so the general pasteboard is not read for them.
    static func insertedText(from old: String, to new: String) -> String? {
        let old = Array(old)
        let new = Array(new)
        var start = 0
        while start < old.count, start < new.count, old[start] == new[start] {
            start += 1
        }
        var end = 0
        while end < old.count - start, end < new.count - start, old[old.count - 1 - end] == new[new.count - 1 - end] {
            end += 1
        }
        let inserted = String(new[start ..< new.count - end])
        return inserted.count > 1 ? inserted : nil
    }
}

enum KeyFile {
    /// Reads a key file picked in the document picker.
    static func read(at url: URL) throws -> String {
        guard url.startAccessingSecurityScopedResource() else {
            throw AppError.readingFile(fileName: url.lastPathComponent)
        }
        defer { url.stopAccessingSecurityScopedResource() }
        return try String(contentsOf: url, encoding: .ascii)
    }

    static func importFailure(fileName: String, error: Error) -> MessageAlert {
        MessageAlert(
            title: "CannotImportFile".localize(),
            message: "FileCannotBeImported.".localize(fileName) | "UnderlyingError".localize(error.localizedDescription)
        )
    }
}
