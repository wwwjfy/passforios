//
//  SettingsSplitViewController.swift
//  pass
//
//  Created by Mingshen Sun on 6/21/17.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import UIKit

class SettingsSplitViewController: UISplitViewController, UISplitViewControllerDelegate {
    /// The screen the user opened next to the settings list, `nil` while the default one is shown.
    weak var openedDetail: UIViewController?

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        preferredDisplayMode = .allVisible
    }

    func splitViewController(
        _: UISplitViewController,
        collapseSecondary secondary: UIViewController,
        onto _: UIViewController
    ) -> Bool {
        // Returning false makes UIKit show the secondary screen on top of the list, true leaves only the list.
        let isDrilledDown = (secondary as? UINavigationController).map { $0.viewControllers.count > 1 } ?? false
        return secondary !== openedDetail && !isDrilledDown
    }
}
