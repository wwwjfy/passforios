//
//  TransferableKey.swift
//  PassCrypto
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation

/// The packets of one OpenPGP key, i.e. a primary key with its user IDs, subkeys and signatures (RFC 9580, section 10).
struct TransferableKey {
    private enum Tag {
        static let secretKey: UInt8 = 5
        static let publicKey: UInt8 = 6
        static let secretSubkey: UInt8 = 7
        static let userID: UInt8 = 13
        static let publicSubkey: UInt8 = 14
    }

    private struct Packet {
        let tag: UInt8
        var body: [UInt8]

        var isPrimaryKey: Bool {
            tag == Tag.secretKey || tag == Tag.publicKey
        }

        var isSecret: Bool {
            tag == Tag.secretKey || tag == Tag.secretSubkey
        }

        var isPublic: Bool {
            tag == Tag.publicKey || tag == Tag.publicSubkey
        }
    }

    private var packets: [Packet]

    /// Reads all keys of an armored block, however long its lines are. Returns `nil` if the block is malformed.
    static func read(fromArmored block: String) -> [Self]? {
        let lines = block.splitByNewline().map(\.trimmed)
        guard let separator = lines.firstIndex(of: "") else {
            return nil
        }
        let body = lines[(separator + 1)...].prefix { !$0.hasPrefix("=") && !$0.hasPrefix("-----END") }
        guard let data = Data(base64Encoded: body.joined()), let packets = readPackets(from: [UInt8](data)) else {
            return nil
        }
        var keys: [Self] = []
        for packet in packets {
            if packet.isPrimaryKey {
                keys.append(Self(packets: [packet]))
            } else if keys.isEmpty {
                return nil
            } else {
                keys[keys.count - 1].packets.append(packet)
            }
        }
        return keys.isEmpty ? nil : keys
    }

    private static func readPackets(from bytes: [UInt8]) -> [Packet]? {
        var packets: [Packet] = []
        var position = 0

        func readNumber(octets: Int) -> Int? {
            guard position + octets <= bytes.count else {
                return nil
            }
            defer { position += octets }
            return bytes[position ..< position + octets].reduce(0) { $0 << 8 | Int($1) }
        }

        while let header = readNumber(octets: 1) {
            guard header & 0x80 != 0 else {
                return nil
            }
            let tag: Int
            let length: Int?
            if header & 0x40 != 0 {
                tag = header & 0x3F
                switch readNumber(octets: 1) {
                case let first? where first < 192:
                    length = first
                case let first? where first < 224:
                    length = readNumber(octets: 1).map { (first - 192) << 8 + $0 + 192 }
                case 255:
                    length = readNumber(octets: 4)
                default:
                    length = nil
                }
            } else {
                tag = header >> 2 & 0x0F
                length = header & 3 == 3 ? nil : readNumber(octets: 1 << (header & 3))
            }
            guard let length, position + length <= bytes.count else {
                return nil
            }
            packets.append(Packet(tag: UInt8(tag), body: Array(bytes[position ..< position + length])))
            position += length
        }
        return packets
    }

    var data: Data {
        var data = Data()
        for packet in packets {
            data.append(0xC0 | packet.tag)
            data.append(0xFF)
            withUnsafeBytes(of: UInt32(packet.body.count).bigEndian) { data.append(contentsOf: $0) }
            data.append(contentsOf: packet.body)
        }
        return data
    }

    var hasUserID: Bool {
        packets.contains { $0.tag == Tag.userID }
    }

    /// Marks secret keys which GnuPG moved to a smart card as absent. GopenPGP only knows the latter kind of stub.
    var replacingCardStubs: Self {
        var key = self
        for index in key.packets.indices where key.packets[index].isSecret {
            key.packets[index].body = Self.replaceCardStub(in: key.packets[index].body)
        }
        return key
    }

    /// The body of a stub ends with the GnuPG extension "GNU", the mode (1: absent, 2: on a card) and, for a card, its
    /// serial number preceded by the number's length.
    private static func replaceCardStub(in body: [UInt8]) -> [UInt8] {
        let gnuExtension: UInt8 = 101
        for serialLength in 0 ... 16 {
            let end = body.count - serialLength - 1
            guard end >= 8 else {
                break
            }
            let marker = body[(end - 6) ..< end]
            if Int(body[end]) == serialLength, marker.first == gnuExtension, marker.suffix(4) == [0x47, 0x4E, 0x55, 2] {
                return body[..<(end - 1)] + [1]
            }
        }
        return body
    }

    /// Whether `secretKey` consists of the same key material as this public key, including all of its subkeys.
    func isPublicPart(of secretKey: Self) -> Bool {
        let secretBodies = secretKey.packets.filter(\.isSecret).map(\.body)
        let publicBodies = packets.filter(\.isPublic).map(\.body)
        return !publicBodies.isEmpty && publicBodies.allSatisfy { publicBody in
            secretBodies.contains { $0.starts(with: publicBody) }
        }
    }
}
