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
    public typealias KeyHandler = @Sendable (String, String) throws -> Void

    private let keyType: CryptographicKey
    private let keyPath: String
    private let keyHandler: KeyHandler

    public init(keyType: CryptographicKey, keyPath: String, keyHandler: @escaping KeyHandler) {
        self.keyType = keyType
        self.keyPath = keyPath
        self.keyHandler = keyHandler
    }

    public func importKeyFromFileSharing() throws {
        try importKey(from: readKeyFromFileSharing())
        try removeKeyFileFromFileSharing()
    }

    public func readKeyFromFileSharing() throws -> String {
        try String(contentsOfFile: keyPath, encoding: .ascii)
    }

    public func removeKeyFileFromFileSharing() throws {
        try FileManager.default.removeItem(atPath: keyPath)
    }

    public func importKey(from string: String) throws {
        guard string.unicodeScalars.allSatisfy(\.isASCII) else {
            throw AppError.encoding
        }
        try keyHandler(string, keyType.getKeychainKey())
    }

    public func importKey(from url: URL) async throws {
        try await importKey(from: Self.readKey(from: url))
    }

    /// Downloads the key in the background.
    public static func readKey(from url: URL) async throws -> String {
        try await Task.detached(priority: .userInitiated) { try String(contentsOf: url, encoding: .ascii) }.value
    }

    public func doesKeyFileExist() -> Bool {
        FileManager.default.fileExists(atPath: keyPath)
    }
}
