//
//  PasswordCrypto.swift
//  PassServices
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation
import PassCore
import PassCrypto
import PassStorage

/// Encrypts and decrypts password files of the store at `storeURL`, with the keys listed in `.gpg-id` files when
/// `Settings.isEnableGPGIDOn` is set.
public struct PasswordCrypto: Sendable {
    public let storeURL: URL
    private let pgpAgent: PGPAgent
    private let settings: Settings

    public init(storeURL: URL, pgpAgent: PGPAgent, settings: Settings) {
        self.storeURL = storeURL
        self.pgpAgent = pgpAgent
        self.settings = settings
    }

    public func decrypt(name: String, path: String, passphraseProvider: PassphraseProvider, keyID: String? = nil) async throws -> sending Password {
        let url = storeURL.appendingPathComponent(path)
        let encryptedData = try Data(contentsOf: url)
        let data: Data?
        if settings.isEnableGPGIDOn {
            let keyID = keyID ?? gpgID(for: url)
            data = try await pgpAgent.decrypt(encryptedData: encryptedData, keyID: keyID, passphraseProvider: passphraseProvider)
        } else {
            data = try await pgpAgent.decrypt(encryptedData: encryptedData, passphraseProvider: passphraseProvider)
        }
        guard let decryptedData = data else {
            throw AppError.decryption
        }
        let plainText = String(data: decryptedData, encoding: .utf8) ?? ""
        return Password(name: name, path: path, plainText: plainText)
    }

    /// Encrypts the content of the password file at `path`.
    public func encrypt(_ plainData: Data, path: String, keyID: String? = nil) async throws -> Data {
        if settings.isEnableGPGIDOn {
            let keyID = keyID ?? gpgID(for: storeURL.appendingPathComponent(path))
            return try await pgpAgent.encrypt(plainData: plainData, keyID: keyID)
        }
        return try await pgpAgent.encrypt(plainData: plainData)
    }

    /// The content of the nearest `.gpg-id` from `url` up to the store root, or an empty string if there is none.
    /// For a `url` outside the store only `url` itself is searched.
    public func gpgID(for url: URL) -> String {
        let rootComponents = storeURL.standardizedFileURL.pathComponents
        var directory = url.standardizedFileURL
        while true {
            let file = directory.appendingPathComponent(".gpg-id")
            if FileManager.default.fileExists(atPath: file.path) {
                return (try? String(contentsOf: file, encoding: .utf8))?.trimmed ?? ""
            }
            let components = directory.pathComponents
            guard components.count > rootComponents.count, components.starts(with: rootComponents) else {
                return ""
            }
            directory.deleteLastPathComponent()
        }
    }
}
