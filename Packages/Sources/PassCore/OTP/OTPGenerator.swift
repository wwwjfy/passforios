//
//  OTPGenerator.swift
//  PassCore
//

import CryptoKit
import Foundation

/// HOTP (RFC 4226) / TOTP (RFC 6238) code generator, plus the Steam Guard representation.
struct OTPGenerator: Equatable {
    enum Factor: Equatable {
        case counter(UInt64)
        case timer(period: TimeInterval)
    }

    enum Algorithm: Equatable {
        case sha1
        case sha256
        case sha512
    }

    enum Representation: Equatable {
        case numeric
        case steamguard
    }

    let factor: Factor
    let secret: Data
    let algorithm: Algorithm
    let digits: Int
    let representation: Representation

    /// Periods whose codes and remaining seconds fit the integer types they are converted to.
    static let validPeriods: ClosedRange<TimeInterval> = 1 ... TimeInterval(UInt32.max)

    /// Fails for a period outside `validPeriods`, or digits outside 6...8 (numeric) / other than 5 (Steam Guard).
    init?(factor: Factor, secret: Data, algorithm: Algorithm, digits: Int, representation: Representation = .numeric) {
        if case let .timer(period) = factor, !Self.validPeriods.contains(period) {
            return nil
        }
        switch (representation, digits) {
        case (.numeric, 6 ... 8), (.steamguard, 5):
            break
        default:
            return nil
        }
        self.factor = factor
        self.secret = secret
        self.algorithm = algorithm
        self.digits = digits
        self.representation = representation
    }

    /// The code at `time`; nil for a TOTP generator and a time before 1970.
    func password(at time: Date) -> String? {
        let counter: UInt64
        switch factor {
        case let .counter(value):
            counter = value
        case let .timer(period):
            let timeSinceEpoch = time.timeIntervalSince1970
            guard timeSinceEpoch >= 0 else {
                return nil
            }
            counter = UInt64(timeSinceEpoch / period)
        }
        return representation.format(truncatedHash(counter: counter), digits: digits)
    }

    func successor() -> Self {
        guard case let .counter(value) = factor else {
            return self
        }
        return Self(factor: .counter(value &+ 1), secret: secret, algorithm: algorithm, digits: digits, representation: representation)!
    }

    private func truncatedHash(counter: UInt64) -> UInt32 {
        let message = withUnsafeBytes(of: counter.bigEndian) { Data($0) }
        let key = SymmetricKey(data: secret)
        let hash: [UInt8] =
            switch algorithm {
            case .sha1:
                Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: key))
            case .sha256:
                Array(HMAC<SHA256>.authenticationCode(for: message, using: key))
            case .sha512:
                Array(HMAC<SHA512>.authenticationCode(for: message, using: key))
            }
        let offset = Int(hash[hash.count - 1] & 0x0F)
        let value = hash[offset ..< offset + 4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        return value & 0x7FFF_FFFF
    }
}

private extension OTPGenerator.Representation {
    static let steamAlphabet = Array("23456789BCDFGHJKMNPQRTVWXY")

    func format(_ truncatedHash: UInt32, digits: Int) -> String {
        switch self {
        case .numeric:
            let code = String(truncatedHash % (0 ..< digits).reduce(UInt32(1)) { value, _ in value * 10 })
            return String(repeating: "0", count: max(0, digits - code.count)) + code
        case .steamguard:
            var value = truncatedHash
            let radix = UInt32(Self.steamAlphabet.count)
            return String((0 ..< digits).map { _ in
                defer { value /= radix }
                return Self.steamAlphabet[Int(value % radix)]
            })
        }
    }
}
