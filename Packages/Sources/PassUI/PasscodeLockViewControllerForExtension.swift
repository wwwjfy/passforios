//
//  PasscodeLockViewControllerForExtension.swift
//  PassUI
//
//  Created by Danny Moesch on 24.08.21.
//  Copyright © 2021 Bob Sun. All rights reserved.
//

import PassServices
import PassStorage
import UIKit

public class PasscodeLockViewControllerForExtension: PasscodeLockViewController {
    public var originalExtensionContext: NSExtensionContext!

    public convenience init(extensionContext: NSExtensionContext, passcodeLock: PasscodeLock, passwordStore: PasswordStore) {
        self.init(passcodeLock: passcodeLock, passwordStore: passwordStore)
        self.originalExtensionContext = extensionContext
    }

    override public func viewDidLoad() {
        super.viewDidLoad()
        cancelButton?.removeTarget(nil, action: nil, for: .allEvents)
        // cancel means cancel the extension
        cancelButton?.addTarget(self, action: #selector(cancelExtension), for: .touchUpInside)
    }

    @objc
    public func cancelExtension() {
        originalExtensionContext.cancelRequest(withError: NSError(domain: "PassExtension", code: 0))
    }
}
