//
//  SettingsRows.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import SwiftUI

/// A row that opens another screen or a link: title, optional value and a disclosure chevron.
struct DisclosureRow: View {
    let title: String
    let value: String?
    let valueFont: Font
    let action: () -> Void

    init(title: String, value: String? = nil, valueFont: Font = .body, action: @escaping () -> Void) {
        self.title = title
        self.value = value
        self.valueFont = valueFont
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .foregroundStyle(Color.primary)
                Spacer()
                if let value {
                    Text(value)
                        .font(valueFont)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .contain)
    }
}

/// A switch with an info button that explains it.
struct ExplainedToggle: View {
    let title: String
    @Binding var isOn: Bool
    let explain: () -> Void

    var body: some View {
        HStack {
            Toggle(title, isOn: $isOn)
            Button(action: explain) {
                Image(systemName: "info.circle")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Help".localize())
        }
    }
}

/// The title and message of an alert with an OK button.
struct MessageAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String

    static func error(_ error: Error) -> Self {
        Self(title: "Error".localize(), message: error.localizedDescription)
    }
}

extension View {
    func messageAlert(_ alert: Binding<MessageAlert?>) -> some View {
        let isPresented = Binding(
            get: { alert.wrappedValue != nil },
            set: { isPresented in
                if !isPresented {
                    alert.wrappedValue = nil
                }
            }
        )
        return self.alert(alert.wrappedValue?.title ?? "", isPresented: isPresented, presenting: alert.wrappedValue) { _ in
            Button("Ok".localize()) {}
        } message: { alert in
            Text(alert.message)
        }
    }
}
