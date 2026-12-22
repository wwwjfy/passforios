//
//  EnvironmentReceiving.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassServices
import UIKit

/// A view controller built by the storyboard that needs the app's services. Whoever shows it passes the environment on
/// with `AppEnvironment.inject(into:)`: the scene for the storyboard's initial screens, a coordinator for the others.
@MainActor
protocol EnvironmentReceiving: AnyObject {
    var environment: AppEnvironment! { get set }
}

extension AppEnvironment {
    /// Hands the environment to `viewController` and to every view controller it contains.
    @MainActor
    func inject(into viewController: UIViewController) {
        (viewController as? EnvironmentReceiving)?.environment = self
        viewController.children.forEach(inject(into:))
    }
}
