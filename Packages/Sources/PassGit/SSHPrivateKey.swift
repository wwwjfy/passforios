//
//  SSHPrivateKey.swift
//  PassGit
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation

enum SSHPrivateKey {
    private static let openSSHHeader = "-----BEGIN OPENSSH PRIVATE KEY-----"
    private static let openSSHMagic = Array("openssh-key-v1".utf8) + [0]

    /// Whether the key in PEM or OpenSSH format is protected by a passphrase. A key in any other format counts as not
    /// encrypted: no passphrase makes a key readable that libssh2 cannot parse.
    static func isEncrypted(_ key: String) -> Bool {
        if key.contains("Proc-Type: 4,ENCRYPTED") || key.contains("-----BEGIN ENCRYPTED PRIVATE KEY-----") {
            return true
        }
        guard let cipherName = openSSHCipherName(of: key) else {
            return false
        }
        return cipherName != "none"
    }

    /// The cipher name stored right after the magic of an OpenSSH key. Only the start of the body is decoded, so a key
    /// that was cut short still yields it.
    private static func openSSHCipherName(of key: String) -> String? {
        guard let header = key.range(of: openSSHHeader) else {
            return nil
        }
        let body = key[header.upperBound...].prefix { $0 != "-" }.filter { !$0.isWhitespace }
        let start = body.prefix(64)
        guard let data = Data(base64Encoded: String(start.prefix(start.count / 4 * 4))) else {
            return nil
        }
        let bytes = Array(data)
        let lengthEnd = openSSHMagic.count + 4
        guard bytes.starts(with: openSSHMagic), bytes.count >= lengthEnd else {
            return nil
        }
        let length = bytes[openSSHMagic.count ..< lengthEnd].reduce(0) { $0 << 8 | Int($1) }
        guard bytes.count >= lengthEnd + length else {
            return nil
        }
        return String(decoding: bytes[lengthEnd ..< lengthEnd + length], as: UTF8.self)
    }
}
