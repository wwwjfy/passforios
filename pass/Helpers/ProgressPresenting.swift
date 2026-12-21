//
//  ProgressPresenting.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation

enum ProgressAppearance {
    case light
    case dark
}

/// Shows a modal status overlay (activity, progress, success or error) on top of the app.
@MainActor
protocol ProgressPresenting: Sendable {
    func setAppearance(_ appearance: ProgressAppearance)
    func show(status: String)
    func showProgress(_ progress: Float, status: String)
    func showSuccess(status: String)
    func showError(status: String)
    func dismiss(after delay: TimeInterval, completion: (() -> Void)?)
}

extension ProgressPresenting {
    static var resultDisplayDuration: TimeInterval { 1 }

    func dismiss(completion: (() -> Void)? = nil) {
        dismiss(after: 0, completion: completion)
    }

    /// Shows a success message and dismisses it after `resultDisplayDuration`.
    func flashSuccess(_ status: String) {
        showSuccess(status: status)
        dismiss(after: Self.resultDisplayDuration, completion: nil)
    }

    /// Shows an error message and dismisses it after `resultDisplayDuration`.
    func flashError(_ status: String) {
        showError(status: status)
        dismiss(after: Self.resultDisplayDuration, completion: nil)
    }
}
