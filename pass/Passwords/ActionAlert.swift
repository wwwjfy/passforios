//
//  ActionAlert.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import SwiftUI

/// An alert with its own buttons, set by a model and shown by its view.
struct ActionAlert: Identifiable {
    struct Action: Identifiable {
        let id = UUID()
        let title: String
        var role: ButtonRole?
        var perform: @MainActor () -> Void = {}

        static func ok(_ perform: @escaping @MainActor () -> Void = {}) -> Self {
            Self(title: "Ok".localize(), perform: perform)
        }

        static func cancel(_ perform: @escaping @MainActor () -> Void = {}) -> Self {
            Self(title: "Cancel".localize(), role: .cancel, perform: perform)
        }
    }

    let id = UUID()
    let title: String
    var message: String?
    let actions: [Action]
}

/// A choice among the imported PGP keys; cancelling runs `cancel`.
struct KeyChoice: Identifiable {
    let id = UUID()
    let keyIDs: [String]
    let choose: @MainActor (String) -> Void
    let cancel: @MainActor () -> Void
}

/// Whether an alert is shown; dismissing clears only the alert that was shown, not one an action set meanwhile.
private func isPresented(_ alert: Binding<ActionAlert?>) -> Binding<Bool> {
    let shown = alert.wrappedValue?.id
    return Binding<Bool>(
        get: { alert.wrappedValue != nil },
        set: { isPresented in
            if !isPresented, alert.wrappedValue?.id == shown {
                alert.wrappedValue = nil
            }
        }
    )
}

/// Whether `item` is shown; dismissing clears only the item that was shown, not one set meanwhile.
func isPresented<Item: Equatable & Sendable>(_ item: Binding<Item?>) -> Binding<Bool> {
    let shown = item.wrappedValue
    return Binding<Bool>(
        get: { item.wrappedValue != nil },
        set: { isPresented in
            if !isPresented, item.wrappedValue == shown {
                item.wrappedValue = nil
            }
        }
    )
}

private func isPresented(_ choice: Binding<KeyChoice?>) -> Binding<Bool> {
    let shown = choice.wrappedValue?.id
    return Binding<Bool>(
        get: { choice.wrappedValue != nil },
        set: { isPresented in
            if !isPresented, choice.wrappedValue?.id == shown {
                choice.wrappedValue = nil
            }
        }
    )
}

extension View {
    func actionAlert(_ alert: Binding<ActionAlert?>) -> some View {
        self.alert(alert.wrappedValue?.title ?? "", isPresented: isPresented(alert), presenting: alert.wrappedValue) { alert in
            ForEach(alert.actions) { action in
                Button(action.title, role: action.role, action: action.perform)
            }
        } message: { alert in
            if let message = alert.message {
                Text(message)
            }
        }
    }

    func keyChoice(_ choice: Binding<KeyChoice?>) -> some View {
        confirmationDialog("Select from imported keys", isPresented: isPresented(choice), titleVisibility: .visible, presenting: choice.wrappedValue) { choice in
            ForEach(choice.keyIDs, id: \.self) { keyID in
                Button(keyID) { choice.choose(keyID) }
            }
            Button("Cancel".localize(), role: .cancel, action: choice.cancel)
        }
    }
}
