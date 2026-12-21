//
//  OTPToken.swift
//  PassCore
//

import Foundation

/// A named OTP generator, read from and written to `otpauth://` URLs
/// ([Key URI Format](https://github.com/google/google-authenticator/wiki/Key-URI-Format)).
public struct OTPToken: Equatable, Sendable {
    let name: String
    let issuer: String
    let generator: OTPGenerator

    init(name: String = "", issuer: String = "", generator: OTPGenerator) {
        self.name = name
        self.issuer = issuer
        self.generator = generator
    }

    var currentPassword: String? {
        generator.password(at: Date())
    }

    func updatedToken() -> Self {
        Self(name: name, issuer: issuer, generator: generator.successor())
    }
}

// MARK: - otpauth URL

public extension OTPToken {
    /// Parses an `otpauth://totp/…` or `otpauth://hotp/…` URL; nil when it is not a valid token.
    init?(url: URL) {
        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard url.scheme == Key.scheme, let token = try? Self(url: url, queryItems: queryItems) else {
            return nil
        }
        self = token
    }
}

extension OTPToken {
    private enum Key {
        static let scheme = "otpauth"
        static let algorithm = "algorithm"
        static let secret = "secret"
        static let counter = "counter"
        static let digits = "digits"
        static let representation = "representation"
        static let period = "period"
        static let issuer = "issuer"
        static let hotp = "hotp"
        static let totp = "totp"
    }

    private struct InvalidURL: Error {}

    private static let algorithmNames: [(OTPGenerator.Algorithm, String)] = [(.sha1, "SHA1"), (.sha256, "SHA256"), (.sha512, "SHA512")]
    private static let representationNames: [(OTPGenerator.Representation, String)] = [(.numeric, "numeric"), (.steamguard, "steamguard")]

    /// URL without the secret, in the query order the app has always written.
    var urlWithoutSecret: URL {
        var components = URLComponents()
        components.scheme = Key.scheme
        components.path = "/" + name
        var queryItems = [
            URLQueryItem(name: Key.algorithm, value: Self.algorithmNames.first { $0.0 == generator.algorithm }!.1),
            URLQueryItem(name: Key.digits, value: String(generator.digits)),
            URLQueryItem(name: Key.representation, value: Self.representationNames.first { $0.0 == generator.representation }!.1),
            URLQueryItem(name: Key.issuer, value: issuer),
        ]
        switch generator.factor {
        case let .timer(period):
            components.host = Key.totp
            queryItems.append(URLQueryItem(name: Key.period, value: String(Int(period))))
        case let .counter(counter):
            components.host = Key.hotp
            queryItems.append(URLQueryItem(name: Key.counter, value: String(counter)))
        }
        components.queryItems = queryItems
        // Never nil: the path starts with "/" and the scheme is valid.
        return components.url!
    }

    private init(url: URL, queryItems: [URLQueryItem]) throws {
        func value(_ name: String) throws -> String? {
            let matches = queryItems.filter { $0.name == name }
            guard matches.count <= 1 else {
                throw InvalidURL()
            }
            return matches.first?.value
        }
        func parse<T>(_ name: String, _ transform: (String) -> T?) throws -> T? {
            guard let raw = try value(name) else {
                return nil
            }
            guard let parsed = transform(raw) else {
                throw InvalidURL()
            }
            return parsed
        }

        let factor: OTPGenerator.Factor
        switch url.host {
        case Key.hotp:
            factor = try .counter(parse(Key.counter) { UInt64($0) } ?? 0)
        case Key.totp:
            factor = try .timer(period: parse(Key.period) { TimeInterval($0) } ?? 30)
        default:
            throw InvalidURL()
        }
        let algorithm = try parse(Key.algorithm) { raw in Self.algorithmNames.first { $0.1 == raw }?.0 } ?? .sha1
        let digits = try parse(Key.digits) { Int($0) } ?? 6
        let representation = try parse(Key.representation) { raw in Self.representationNames.first { $0.1 == raw }?.0 } ?? .numeric
        guard let secret = try value(Key.secret).map(Base32.decode),
              let generator = OTPGenerator(factor: factor, secret: secret, algorithm: algorithm, digits: digits, representation: representation) else {
            throw InvalidURL()
        }

        let fullName = String(url.path.dropFirst())
        let issuer: String =
            if let issuer = try value(Key.issuer) {
                issuer
            } else if let separator = fullName.range(of: ":") {
                String(fullName[..<separator.lowerBound])
            } else {
                ""
            }
        self.init(name: Self.shortName(byTrimming: issuer, from: fullName), issuer: issuer, generator: generator)
    }

    private static func shortName(byTrimming issuer: String, from fullName: String) -> String {
        let prefix = issuer + ":"
        guard !issuer.isEmpty, fullName.hasPrefix(prefix) else {
            return fullName
        }
        return fullName.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
    }
}
