//
//  UITestMode.swift
//  PassStorage
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation

/// UI test mode, compiled into Debug builds only and enabled by a launch argument.
///
/// When enabled, the app keeps all data in a throwaway directory in its own temporary folder, a separate defaults suite
/// and an in-memory keychain. The real app group container, defaults suite and keychain items are never read or written.
public enum UITestMode {
    public static let launchArgument = "--pass-ui-test-mode"

    public enum EnvironmentKey {
        public static let pgpPublicKey = "PASS_UITEST_PGP_PUBLIC_KEY"
        public static let pgpPrivateKey = "PASS_UITEST_PGP_PRIVATE_KEY"
        public static let pgpPassphrase = "PASS_UITEST_PGP_PASSPHRASE"
        /// JSON object mapping password paths (e.g. `email/work.gpg`) to their plain text.
        public static let passwords = "PASS_UITEST_PASSWORDS"
    }

    public static let isEnabled = isEnabled(arguments: ProcessInfo.processInfo.arguments)

    public static let containerURL = FileManager.default.temporaryDirectory.appendingPathComponent("UITestContainer", isDirectory: true)
    public static let defaultsSuiteName = Globals.bundleIdentifier + ".uitest"

    static func isEnabled(arguments: [String]) -> Bool {
        #if DEBUG
            arguments.contains(launchArgument)
        #else
            false
        #endif
    }
}
