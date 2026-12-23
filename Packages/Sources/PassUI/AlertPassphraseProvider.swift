//
//  AlertPassphraseProvider.swift
//  PassUI
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import UIKit

/// Asks for passphrases with a secure-text alert presented on `controller`.
public struct AlertPassphraseProvider: PassphraseProvider {
    private weak var controller: UIViewController?
    private let willPresent: @MainActor () -> Void

    /// Answers `nil` once `controller` is gone. `willPresent` runs on the main thread right before each alert, e.g. to
    /// dismiss a progress HUD.
    public init(controller: UIViewController?, willPresent: @escaping @MainActor () -> Void = {}) {
        self.controller = controller
        self.willPresent = willPresent
    }

    public func passphrase(for request: PassphraseRequest, prefill: String?) async -> String? {
        await present(request, prefill: prefill)
    }

    @MainActor
    private func present(_ request: PassphraseRequest, prefill: String?) async -> String? {
        guard let controller else {
            return nil
        }
        willPresent()
        return await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: Self.title(for: request), message: Self.message(for: request), preferredStyle: .alert)
            alert.addTextField {
                $0.text = prefill ?? ""
                $0.isSecureTextEntry = true
            }
            alert.addAction(
                .ok { [weak alert] _ in
                    continuation.resume(returning: alert?.textFields?.first?.text ?? "")
                }
            )
            if case .git = request {
                alert.addAction(
                    .cancel { _ in
                        continuation.resume(returning: nil)
                    }
                )
            }
            controller.present(alert, animated: true)
        }
    }

    public static func title(for request: PassphraseRequest) -> String {
        switch request {
        case let .pgpKey(keyID) where keyID.isEmpty:
            return "Passphrase".localize()
        case let .pgpKey(keyID):
            return "Passphrase".localize() + " (\(keyID.suffix(8)))"
        case .git:
            return "Password".localize()
        }
    }

    public static func message(for request: PassphraseRequest) -> String {
        switch request {
        case .pgpKey:
            return "FillInPgpPassphrase.".localize()
        case let .git(message):
            return message
        }
    }
}
