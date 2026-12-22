//
//  PasscodeLock.swift
//  PassStorage
//
//  Created by Yishi Lin on 28/1/2018.
//  Copyright © 2017 Yishi Lin. All rights reserved.
//

public final class PasscodeLock: Sendable {
    public static let identifier = Globals.bundleIdentifier + "passcode"

    private let keyStore: KeyStore

    private var passcode: String? {
        keyStore.get(for: Self.identifier)
    }

    public init(keyStore: KeyStore) {
        self.keyStore = keyStore
    }

    public var hasPasscode: Bool {
        passcode != nil
    }

    public func save(passcode: String) {
        try? keyStore.add(string: passcode, for: Self.identifier)
    }

    public func check(passcode: String) -> Bool {
        self.passcode == passcode
    }

    public func delete() {
        keyStore.removeContent(for: Self.identifier)
    }

    /// Moves a passcode that early versions kept in the settings into the keychain. The setting is cleared only once the
    /// passcode is stored.
    static func importLegacyPasscode(settings: Settings, keyStore: KeyStore) throws {
        guard let passcode = settings.passcodeKey else {
            return
        }
        try keyStore.add(string: passcode, for: identifier)
        settings.passcodeKey = nil
    }
}
