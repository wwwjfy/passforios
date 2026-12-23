//
//  VisiblePresenter.swift
//  PassUI
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import UIKit

/// Presents on `host`, or runs work that may present on it, once its view is in a window. The system may ask an extension
/// for work before its view appears, and UIKit drops presentations from a view outside the window hierarchy.
@MainActor
public final class VisiblePresenter {
    private weak var host: UIViewController?
    private var pending: (() -> Void)?

    public init(host: UIViewController) {
        self.host = host
    }

    public func present(_ controller: UIViewController) {
        whenVisible { [weak host] in
            host?.present(controller, animated: true)
        }
    }

    /// Runs `work` at once if the host is visible, otherwise when it appears. Later work replaces work still waiting.
    public func whenVisible(_ work: @escaping () -> Void) {
        guard host?.viewIfLoaded?.window != nil else {
            pending = work
            return
        }
        work()
    }

    /// Call from the host's `viewDidAppear(_:)`.
    public func hostDidAppear() {
        guard let work = pending else {
            return
        }
        pending = nil
        whenVisible(work)
    }
}
