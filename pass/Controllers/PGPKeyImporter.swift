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
}

extension PGPKeyImporter {
    static var isCurrentKeySource: Bool {
        Defaults.pgpKeySource == keySource
    }

    func doAfterImport() {}
}
