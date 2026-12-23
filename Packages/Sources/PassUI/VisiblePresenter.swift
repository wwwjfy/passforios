//
//  VisiblePresenter.swift
//  PassUI
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import UIKit

/// Presents on `host` once its view is in a window. The system may ask an extension for work before its view appears,
/// and UIKit drops presentations from a view outside the window hierarchy.
@MainActor
public final class VisiblePresenter {
    private weak var host: UIViewController?
    private var pending: UIViewController?

    public init(host: UIViewController) {
        self.host = host
    }

    public func present(_ controller: UIViewController) {
        guard let host, host.viewIfLoaded?.window != nil else {
            pending = controller
            return
        }
        host.present(controller, animated: true)
    }

    /// Call from the host's `viewDidAppear(_:)`.
    public func hostDidAppear() {
        guard let controller = pending else {
            return
        }
        pending = nil
        present(controller)
    }
}
