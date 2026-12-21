//
//  Base32.swift
//  PassCore
//

import Foundation

/// RFC 4648 Base32, with the lenient decoding the app has always used for OTP secrets: case-insensitive, `=` removed,
/// characters outside the alphabet (spaces, dashes, `0`, `1`, `8`, `9`, ...) skipped. Non-ASCII input decodes to empty data.
enum Base32 {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)

    private static let decodingTable: [UInt8?] = {
        var table = [UInt8?](repeating: nil, count: 256)
        for (value, character) in alphabet.enumerated() {
            table[Int(character)] = UInt8(value)
            if UInt8(ascii: "A") ... UInt8(ascii: "Z") ~= character {
                table[Int(character + 0x20)] = UInt8(value)
            }
        }
        return table
    }()

    /// Decoded byte count for a trailing group of 0...7 symbols.
    private static let partialGroupByteCount = [0, 1, 1, 1, 2, 3, 3, 4]

    static func decode(_ string: String) -> Data {
        guard string.allSatisfy(\.isASCII) else {
            return Data()
        }
        let values = string.utf8.compactMap { decodingTable[Int($0)] }
        var data = Data(capacity: (values.count + 7) / 8 * 5)
        var index = values.startIndex
        while index < values.endIndex {
            let groupEnd = min(index + 8, values.endIndex)
            var group = Array(values[index ..< groupEnd])
            let symbolCount = group.count
            group += Array(repeating: 0, count: 8 - symbolCount)
            let bits = group.reduce(UInt64(0)) { $0 << 5 | UInt64($1) }
            let bytes = (0 ..< 5).map { UInt8(truncatingIfNeeded: bits >> (32 - 8 * $0)) }
            data.append(contentsOf: bytes.prefix(symbolCount == 8 ? 5 : partialGroupByteCount[symbolCount]))
            index = groupEnd
        }
        return data
    }

    static func encode(_ data: Data) -> String {
        var output = [UInt8]()
        output.reserveCapacity((data.count + 4) / 5 * 8)
        var buffer: UInt32 = 0
        var bitCount = 0
        for byte in data {
            buffer = buffer << 8 | UInt32(byte)
            bitCount += 8
            while bitCount >= 5 {
                bitCount -= 5
                output.append(alphabet[Int(buffer >> UInt32(bitCount) & 0x1F)])
            }
        }
        if bitCount > 0 {
            output.append(alphabet[Int(buffer << UInt32(5 - bitCount) & 0x1F)])
        }
        while !output.count.isMultiple(of: 8) {
            output.append(UInt8(ascii: "="))
        }
        return String(decoding: output, as: UTF8.self)
    }
}
