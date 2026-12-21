//
//  TokenBuilder.swift
//  PassCore
//
//  Created by Danny Moesch on 01.12.18.
//  Copyright © 2018 Bob Sun. All rights reserved.
//

import Foundation

/// Help building an OTP token from given data.
///
/// There is currently support for TOTP and HOTP tokens:
///
/// * Necessary TOTP data
///   * secret: `secretsecretsecretsecretsecretsecret`
///   * type: `totp`
///   * algorithm: `sha1` (default: `sha1`, optional)
///   * period: `30` (default: `30`, optional)
///   * digits: `6` (default: `6`, optional)
///
/// * Necessary HOTP data
///   * secret: `secretsecretsecretsecretsecretsecret`
///   * type: `hotp`
///   * counter: `1`
///   * digits: `6` (default: `6`, optional)
///
class TokenBuilder {
    private var name: String = ""
    private var secret: Data?
    private var type: OTPType = .totp
    private var algorithm: OTPGenerator.Algorithm = .sha1
    private var digits: Int? = Constants.DEFAULT_DIGITS
    private var period: Double? = Constants.DEFAULT_PERIOD
    private var counter: UInt64? = Constants.DEFAULT_COUNTER
    private var representation: OTPGenerator.Representation = Constants.DEFAULT_REPRESENTATION

    func usingName(_ name: String) -> TokenBuilder {
        self.name = name
        return self
    }

    func usingSecret(_ secret: String?) -> TokenBuilder {
        if let secret, case let secretData = Base32.decode(secret), !secretData.isEmpty {
            self.secret = secretData
        }
        return self
    }

    func usingType(_ type: String?) -> TokenBuilder {
        self.type = OTPType(name: type)
        return self
    }

    func usingAlgorithm(_ algorithm: String?) -> TokenBuilder {
        switch algorithm?.lowercased() {
        case Constants.SHA256:
            self.algorithm = .sha256
        case Constants.SHA512:
            self.algorithm = .sha512
        default:
            self.algorithm = .sha1
        }
        return self
    }

    func usingDigits(_ digits: String?) -> TokenBuilder {
        if let digits {
            self.digits = Int(digits)
        }
        return self
    }

    func usingPeriod(_ period: String?) -> TokenBuilder {
        if let period {
            self.period = Double(period)
        }
        return self
    }

    func usingCounter(_ counter: String?) -> TokenBuilder {
        self.counter = counter == nil ? nil : UInt64(counter!)
        return self
    }

    func usingRepresentation(_ representation: String?) -> TokenBuilder {
        switch representation {
        case "numeric":
            self.representation = .numeric
        case "steamguard":
            self.representation = .steamguard
        default:
            self.representation = .numeric
        }
        return self
    }

    func build() -> OTPToken? {
        guard secret != nil, digits != nil else {
            return nil
        }

        switch type {
        case .totp:
            return period == nil ? nil : createToken(factor: .timer(period: period!))
        case .hotp:
            return counter == nil ? nil : createToken(factor: .counter(counter!))
        default:
            return nil
        }
    }

    private func createToken(factor: OTPGenerator.Factor) -> OTPToken? {
        guard let generator = OTPGenerator(factor: factor, secret: secret!, algorithm: algorithm, digits: digits!, representation: representation) else {
            return nil
        }
        return OTPToken(name: name, issuer: "", generator: generator)
    }
}
