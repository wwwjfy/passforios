//
//  PGPKeyImporter.swift
//  pass
//
//  Created by Danny Moesch on 07.02.20.
//  Copyright © 2020 Bob Sun. All rights reserved.
//

import PassStorage

@MainActor
protocol PGPKeyImporter: KeyImporter {
    /// A `nil` private key keeps the stored one.
    func readKeys() async throws -> (publicKey: String, privateKey: String?)

    func doAfterImport()

    /// Shown by the settings list after a successful import.
    var reminderAfterImport: MessageAlert? { get }
}

extension PGPKeyImporter {
    static var isCurrentKeySource: Bool {
        Defaults.pgpKeySource == keySource
    }

    func doAfterImport() {}

    var reminderAfterImport: MessageAlert? {
        nil
    }
}
