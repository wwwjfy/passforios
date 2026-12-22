//
//  PublicKeyEncryptedSessionKey.swift
//  PassCrypto
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation

/// Reads the RSA-encrypted session key (RFC 9580 §5.1) that the OpenPGP card deciphers.
enum PublicKeyEncryptedSessionKey {
    private static let packetTag: UInt8 = 1
    private static let rsaAlgorithms: Set<UInt8> = [1, 2]

    /// The value of the first MPI of the first public-key encrypted session key packet, as stored in the message.
    /// Returns `nil` when that packet is missing, malformed, not version 3 or not for an RSA key.
    static func encryptedMPI1(fromBinaryMessage message: Data) -> Data? {
        var reader = ByteReader(Array(message))
        while let (tag, body) = reader.nextPacket() {
            if tag == packetTag {
                return rsaMPI1(fromPacketBody: body)
            }
        }
        return nil
    }

    private static func rsaMPI1(fromPacketBody body: [UInt8]) -> Data? {
        var reader = ByteReader(body)
        guard reader.readByte() == 3, reader.read(count: 8) != nil,
              let algorithm = reader.readByte(), rsaAlgorithms.contains(algorithm),
              let bitLength = reader.readUInt16() else {
            return nil
        }
        return reader.read(count: (Int(bitLength) + 7) / 8).map { Data($0) }
    }
}

private struct ByteReader {
    private let bytes: [UInt8]
    private var offset = 0

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    mutating func readByte() -> UInt8? {
        read(count: 1)?.first
    }

    mutating func readUInt16() -> UInt16? {
        read(count: 2).map { UInt16($0[0]) << 8 | UInt16($0[1]) }
    }

    mutating func readUInt32() -> UInt32? {
        read(count: 4).map { $0.reduce(0) { $0 << 8 | UInt32($1) } }
    }

    mutating func read(count: Int) -> [UInt8]? {
        guard count >= 0, count <= bytes.count - offset else {
            return nil
        }
        defer { offset += count }
        return Array(bytes[offset ..< offset + count])
    }

    /// Reads one packet with a definite length (RFC 9580 §4.2). Partial and indeterminate lengths end the scan:
    /// they are only used for data packets, which come after the session key packets.
    mutating func nextPacket() -> (tag: UInt8, body: [UInt8])? {
        guard let header = readByte(), header & 0x80 != 0 else {
            return nil
        }
        let tag: UInt8
        let length: Int?
        if header & 0x40 != 0 {
            tag = header & 0x3F
            length = readNewFormatLength()
        } else {
            tag = (header >> 2) & 0x0F
            length = readLegacyFormatLength(lengthType: header & 0x03)
        }
        guard let length, let body = read(count: length) else {
            return nil
        }
        return (tag, body)
    }

    private mutating func readNewFormatLength() -> Int? {
        guard let first = readByte() else {
            return nil
        }
        switch first {
        case 0 ..< 192:
            return Int(first)
        case 192 ..< 224:
            return readByte().map { (Int(first) - 192) << 8 + Int($0) + 192 }
        case 255:
            return readUInt32().map { Int($0) }
        default:
            return nil
        }
    }

    private mutating func readLegacyFormatLength(lengthType: UInt8) -> Int? {
        switch lengthType {
        case 0:
            readByte().map { Int($0) }
        case 1:
            readUInt16().map { Int($0) }
        case 2:
            readUInt32().map { Int($0) }
        default:
            nil
        }
    }
}
