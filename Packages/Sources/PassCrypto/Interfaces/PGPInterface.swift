//
//  PGPInterface.swift
//  PassCrypto
//
//  Created by Danny Moesch on 08.09.19.
//  Copyright © 2019 Bob Sun. All rights reserved.
//

import Foundation

public protocol PGPInterface {
    func decrypt(encryptedData: Data, keyID: String?, passphrase: String) throws -> Data?

    func encrypt(plainData: Data, keyID: String?, armored: Bool) throws -> Data

    func containsPublicKey(with keyID: String) -> Bool

    func containsPrivateKey(with keyID: String) -> Bool

    var keyID: [String] { get }

    var shortKeyID: [String] { get }

    /// Whether the private text is blank or consists of complete armored blocks that hold at least one
    /// private key. Public keys in the private text are ignored.
    var hasWellFormedPrivateKeys: Bool { get }

    /// Whether the public text holds no private key.
    var hasPublicKeysOnly: Bool { get }
}

/// Throws `AppError.pgpKeyNotSupported` for keys GopenPGP rejects, and `AppError.keyImport` for malformed ones.
public func makePGPInterface(publicArmoredKey: String, privateArmoredKey: String) throws -> PGPInterface {
    try GopenPGPInterface(publicArmoredKey: publicArmoredKey, privateArmoredKey: privateArmoredKey)
}
