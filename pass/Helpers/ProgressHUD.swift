//
//  ProgressHUD.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import UIKit

/// App-wide status overlay on the key window.
@MainActor
final class ProgressHUD: ProgressPresenting {
    static let shared = ProgressHUD()

    private static let fadeDuration: TimeInterval = 0.15
    private static let popScale: CGFloat = 1.3

    private let window: @MainActor () -> UIWindow?
    private let postAccessibility: (UIAccessibility.Notification, String?) -> Void
    private let overlay = ProgressHUDView()
    private var isShown = false
    private var autoDismissal: Task<Void, Never>?

    init(
        window: @escaping @MainActor () -> UIWindow? = ProgressHUD.frontWindow,
        postAccessibility: @escaping (UIAccessibility.Notification, String?) -> Void = { UIAccessibility.post(notification: $0, argument: $1) }
    ) {
        self.window = window
        self.postAccessibility = postAccessibility
    }

    /// How long a success or error message stays up if nobody dismisses it.
    static func displayDuration(for status: String) -> TimeInterval {
        max(TimeInterval(status.count) * 0.06 + 0.5, 5)
    }

    /// The HUD stays below windows above the normal level, such as the passcode lock.
    private static func frontWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .last { $0.isKeyWindow && !$0.isHidden && $0.alpha > 0 && $0.windowLevel == .normal }
    }

    /// Until this is called, the HUD follows the system appearance and lets touches through.
    func setAppearance(_ appearance: ProgressAppearance) {
        overlay.appearance = appearance
    }

    func show(status: String) {
        show(.activity, status: status)
    }

    func showProgress(_ progress: Float, status: String) {
        show(.progress(progress), status: status)
    }

    func showSuccess(status: String) {
        show(.success, status: status)
        dismissAutomatically(after: Self.displayDuration(for: status))
    }

    func showError(status: String) {
        show(.error, status: status)
        dismissAutomatically(after: Self.displayDuration(for: status))
    }

    /// A delayed dismissal also hides whatever is shown in the meantime, so progress reported late cannot block the app.
    /// `completion` runs once the HUD is gone, but not if something new is shown while it fades out.
    func dismiss(after delay: TimeInterval, completion: (() -> Void)?) {
        guard delay > 0 else {
            fadeOut(completion: completion)
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(delay))
            fadeOut(completion: completion)
        }
    }

    private func show(_ indicator: ProgressHUDView.Indicator, status: String) {
        autoDismissal?.cancel()
        autoDismissal = nil

        UIView.performWithoutAnimation {
            attachOverlay()
            overlay.update(indicator: indicator, status: status)
            overlay.layoutIfNeeded()
        }

        guard !isShown else {
            announce(status)
            return
        }
        isShown = true
        overlay.panel.transform = CGAffineTransform(scaleX: Self.popScale, y: Self.popScale)
        UIView.animate(
            withDuration: Self.fadeDuration,
            delay: 0,
            options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseIn]
        ) { [overlay] in
            overlay.panel.transform = .identity
            overlay.setContentVisible(true)
        } completion: { [self] _ in
            if isShown {
                announce(overlay.status)
            }
        }
    }

    private func attachOverlay() {
        if let superview = overlay.superview {
            superview.bringSubviewToFront(overlay)
        } else if let window = window() {
            overlay.frame = window.bounds
            window.addSubview(overlay)
        }
    }

    private func dismissAutomatically(after delay: TimeInterval) {
        autoDismissal = Task {
            try? await Task.sleep(for: .seconds(delay))
            if !Task.isCancelled {
                fadeOut(completion: nil)
            }
        }
    }

    private func fadeOut(completion: (() -> Void)?) {
        isShown = false
        UIView.animate(
            withDuration: Self.fadeDuration,
            delay: 0,
            options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut]
        ) { [overlay] in
            overlay.panel.transform = CGAffineTransform(scaleX: 1 / Self.popScale, y: 1 / Self.popScale)
            overlay.setContentVisible(false)
        } completion: { [self] _ in
            guard !isShown else {
                return
            }
            autoDismissal?.cancel()
            autoDismissal = nil
            overlay.removeFromSuperview()
            completion?()
        }
    }

    private func announce(_ status: String) {
        postAccessibility(.screenChanged, nil)
        postAccessibility(.announcement, status)
    }
}
