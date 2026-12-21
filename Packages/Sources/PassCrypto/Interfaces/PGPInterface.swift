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
}

/// Loads the key pair with GopenPGP and falls back to ObjectivePGP for keys GopenPGP rejects.
public func makePGPInterface(publicArmoredKey: String, privateArmoredKey: String) throws -> PGPInterface {
    do {
        return try GopenPGPInterface(publicArmoredKey: publicArmoredKey, privateArmoredKey: privateArmoredKey)
    } catch {
        return try ObjectivePGPInterface(publicArmoredKey: publicArmoredKey, privateArmoredKey: privateArmoredKey)
    }
}
