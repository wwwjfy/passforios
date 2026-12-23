//
//  PasswordOtpTest.swift
//  PassCoreTests
//

import XCTest

@testable import PassCore

final class PasswordOtpTest: XCTestCase {
    private let rfcSecretSha1 = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
    private let rfcSecretSha256 = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZA===="
    private let rfcSecretSha512 = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNA="

    private func makePassword(_ lines: String...) -> Password {
        Password(name: "name", path: "dir/name.gpg", plainText: lines.joined(separator: "\n"))
    }

    func testHotpRfc4226Codes() {
        let expected = ["755224", "287082", "359152", "969429", "338314", "254676", "287922", "162583", "399871", "520489"]
        expected.enumerated().forEach { counter, code in
            let password = makePassword("pw", "otpauth://hotp/name?secret=\(rfcSecretSha1)&counter=\(counter)")
            XCTAssertEqual(password.otpType, .hotp)
            XCTAssertEqual(password.currentOtp, code)
        }
    }

    func testHotpRfc6238Codes() {
        [
            ("SHA1", rfcSecretSha1, 1, "94287082"),
            ("SHA256", rfcSecretSha256, 1, "46119246"),
            ("SHA512", rfcSecretSha512, 1, "90693936"),
            ("SHA1", rfcSecretSha1, 37_037_036, "07081804"),
            ("SHA256", rfcSecretSha256, 37_037_036, "68084774"),
            ("SHA512", rfcSecretSha512, 37_037_036, "25091201"),
            ("SHA1", rfcSecretSha1, 666_666_666, "65353130"),
            ("SHA256", rfcSecretSha256, 666_666_666, "77737706"),
            ("SHA512", rfcSecretSha512, 666_666_666, "47863826"),
        ].forEach { algorithm, secret, counter, code in
            let password = makePassword("pw", "otpauth://hotp/name?secret=\(secret)&algorithm=\(algorithm)&digits=8&counter=\(counter)")
            XCTAssertEqual(password.currentOtp, code, "\(algorithm) \(counter)")
        }
    }

    func testHotpFromFields() {
        let password = makePassword("pw", "otp_type: hotp", "otp_secret: \(rfcSecretSha1)", "otp_counter: 3", "otp_algorithm: SHA1", "otp_digits: 6")
        XCTAssertEqual(password.otpType, .hotp)
        XCTAssertEqual(password.currentOtp, "969429")
    }

    func testFieldsWithoutDigitsAndPeriodUseDefaults() {
        let totp = makePassword("pw", "otp_type: totp", "otp_secret: \(rfcSecretSha1)")
        XCTAssertEqual(totp.otpType, .totp)
        XCTAssertEqual(totp.currentOtp?.count, 6)

        let hotp = makePassword("pw", "otp_type: hotp", "otp_secret: \(rfcSecretSha1)", "otp_counter: 3")
        XCTAssertEqual(hotp.otpType, .hotp)
        XCTAssertEqual(hotp.currentOtp, "969429")
        XCTAssertEqual(hotp.getNextHotp(), "338314")
        XCTAssertEqual(hotp.plainText, "pw\notpauth://hotp/name?algorithm=SHA1&digits=6&representation=numeric&issuer=&counter=4&secret=\(rfcSecretSha1)")
    }

    func testLenientSecretDecoding() {
        [
            "gezd gnbv gy3t qojq gezd gnbv gy3t qojq",
            "GEZD-GNBV-GY3T-QOJQ-GEZD-GNBV-GY3T-QOJQ",
            "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ====",
            "GEZDGNBV0189GY3TQOJQGEZDGNBVGY3TQOJQ",
        ].forEach { secret in
            let password = makePassword("pw", "otp_type: hotp", "otp_secret: \(secret)", "otp_counter: 0", "otp_digits: 6")
            XCTAssertEqual(password.currentOtp, "755224", secret)
        }
    }

    func testSteamguardHotp() {
        let password = makePassword("pw", "otpauth://hotp/name?secret=\(rfcSecretSha1)&digits=5&representation=steamguard&counter=0")
        XCTAssertEqual(password.currentOtp, "GG5F5")
    }

    func testEmptySecretInURL() {
        let password = makePassword("pw", "otpauth://hotp/name?secret=&counter=0")
        XCTAssertEqual(password.otpType, .hotp)
        XCTAssertEqual(password.currentOtp, "328482")
    }

    func testInvalidOtpauthURLs() {
        [
            "otpauth://hotp/name?counter=0",
            "otpauth://hotp/name?secret=\(rfcSecretSha1)&secret=\(rfcSecretSha1)",
            "otpauth://hotp/name?secret=\(rfcSecretSha1)&algorithm=sha1",
            "otpauth://hotp/name?secret=\(rfcSecretSha1)&algorithm=MD5",
            "otpauth://hotp/name?secret=\(rfcSecretSha1)&digits=5",
            "otpauth://hotp/name?secret=\(rfcSecretSha1)&digits=9",
            "otpauth://hotp/name?secret=\(rfcSecretSha1)&digits=six",
            "otpauth://hotp/name?secret=\(rfcSecretSha1)&digits=6&representation=steamguard",
            "otpauth://hotp/name?secret=\(rfcSecretSha1)&representation=Numeric",
            "otpauth://hotp/name?secret=\(rfcSecretSha1)&counter=-1",
            "otpauth://totp/name?secret=\(rfcSecretSha1)&period=0",
            "otpauth://totp/name?secret=\(rfcSecretSha1)&period=abc",
            "otpauth://other/name?secret=\(rfcSecretSha1)",
            "otpauth:///name?secret=\(rfcSecretSha1)",
        ].forEach { url in
            let password = makePassword("pw", url)
            XCTAssertEqual(password.otpType, OTPType.none, url)
            XCTAssertNil(password.currentOtp, url)
        }
    }

    func testOtpauthDefaults() {
        let password = makePassword("pw", "otpauth://hotp/name?secret=\(rfcSecretSha1)")
        XCTAssertEqual(password.currentOtp, "755224")
        let totp = makePassword("pw", "otpauth://totp/name?secret=\(rfcSecretSha1)&period=1.5")
        XCTAssertEqual(totp.otpType, .totp)
        XCTAssertEqual(totp.currentOtp?.count, 6)
    }

    func testUppercaseHost() {
        let password = makePassword("pw", "otpauth://HOTP/name?secret=\(rfcSecretSha1)")
        XCTAssertEqual(password.otpType, OTPType.none)
    }

    func testNextHotpRewritesOtpauthLine() {
        let password = makePassword(
            "pw",
            "user: me",
            "otpauth://hotp/Issuer:Some%20Name?secret=\(rfcSecretSha1)&issuer=Issuer&counter=4&algorithm=SHA256",
            "note: n"
        )
        XCTAssertEqual(password.getNextHotp(), "697997")
        XCTAssertEqual(
            password.plainText,
            "pw\nuser: me\notpauth://hotp/Some%20Name?algorithm=SHA256&digits=6&representation=numeric&issuer=Issuer&counter=5&secret=\(rfcSecretSha1)\nnote: n"
        )
    }

    func testNextHotpReplacesFieldsWithOtpauth() {
        let password = makePassword("pw", "otp_type: hotp", "user: me", "otp_secret: gezdgnbvgy3tqojqgezdgnbvgy3tqojq", "otp_counter: 8", "otp_digits: 7")
        XCTAssertEqual(password.getNextHotp(), "5520489")
        XCTAssertEqual(
            password.plainText,
            "pw\nuser: me\notpauth://hotp/name?algorithm=SHA1&digits=7&representation=numeric&issuer=&counter=9&secret=\(rfcSecretSha1)"
        )
        XCTAssertEqual(password.otpType, .hotp)
    }

    func testNextHotpEncodesPartialSecret() {
        let password = makePassword("pw", "otpauth://hotp/n?secret=MZXW6YQ&counter=0&issuer=")
        XCTAssertNotNil(password.getNextHotp())
        XCTAssertEqual(password.plainText, "pw\notpauth://hotp/n?algorithm=SHA1&digits=6&representation=numeric&issuer=&counter=1&secret=MZXW6YQ=")
    }

    func testOutOfRangePeriodsGiveNoOtpInsteadOfCrashing() {
        for period in ["1e-11", "inf", "1e400"] {
            let fromURL = makePassword("pw", "otpauth://totp/name?secret=\(rfcSecretSha1)&period=\(period)")
            let fromFields = makePassword("pw", "otp_type: totp", "otp_secret: \(rfcSecretSha1)", "otp_period: \(period)")
            for password in [fromURL, fromFields] {
                XCTAssertEqual(password.otpType, .none, period)
                XCTAssertNil(password.currentOtp, period)
                XCTAssertNil(password.getOtpStrings(), period)
            }
        }
    }

    func testNextHotpAfterTheLargestCounterWrapsToZero() {
        let password = makePassword("pw", "otpauth://hotp/n?secret=\(rfcSecretSha1)&counter=18446744073709551615&issuer=")
        XCTAssertEqual(password.getNextHotp(), "755224")
        XCTAssertEqual(password.plainText, "pw\notpauth://hotp/n?algorithm=SHA1&digits=6&representation=numeric&issuer=&counter=0&secret=\(rfcSecretSha1)")
    }
}
