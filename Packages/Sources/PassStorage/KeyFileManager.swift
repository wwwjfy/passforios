//
//  KeyFileManager.swift
//  PassStorage
//
//  Created by Danny Moesch on 29.06.19.
//  Copyright © 2019 Bob Sun. All rights reserved.
//

import Foundation
import PassCore

public final class KeyFileManager: Sendable {
    public typealias KeyHandler = @Sendable (String, String) -> Void

    private let keyType: CryptographicKey
    private let keyPath: String
    private let keyHandler: KeyHandler

    public init(keyType: CryptographicKey, keyPath: String, keyHandler: @escaping KeyHandler) {
        self.keyType = keyType
        self.keyPath = keyPath
        self.keyHandler = keyHandler
    }

    public func importKeyFromFileSharing() throws {
        let keyFileContent = try String(contentsOfFile: keyPath, encoding: .ascii)
        try importKey(from: keyFileContent)
        try FileManager.default.removeItem(atPath: keyPath)
    }

    public func importKey(from string: String) throws {
        guard string.unicodeScalars.allSatisfy(\.isASCII) else {
            throw AppError.encoding
        }
        keyHandler(string, keyType.getKeychainKey())
    }

    /// Downloads the key in the background.
    public func importKey(from url: URL) async throws {
        let key = try await Task.detached(priority: .userInitiated) { try String(contentsOf: url, encoding: .ascii) }.value
        try importKey(from: key)
    }

    public func doesKeyFileExist() -> Bool {
        FileManager.default.fileExists(atPath: keyPath)
    }
}
