//
//  OTPGeneratorTest.swift
//  PassCoreTests
//

import XCTest

@testable import PassCore

final class OTPGeneratorTest: XCTestCase {
    private let sha1Secret = Data("12345678901234567890".utf8)
    private let sha256Secret = Data("12345678901234567890123456789012".utf8)
    private let sha512Secret = Data(String(repeating: "1234567890", count: 7).prefix(64).utf8)

    func testRfc6238Totp() {
        let vectors: [TimeInterval: [String]] = [
            59: ["94287082", "46119246", "90693936"],
            1_111_111_109: ["07081804", "68084774", "25091201"],
            1_111_111_111: ["14050471", "67062674", "99943326"],
            1_234_567_890: ["89005924", "91819424", "93441116"],
            2_000_000_000: ["69279037", "90698825", "38618901"],
            20_000_000_000: ["65353130", "77737706", "47863826"],
        ]
        for (time, codes) in vectors {
            let date = Date(timeIntervalSince1970: time)
            XCTAssertEqual(totp(sha1Secret, .sha1).password(at: date), codes[0], "\(time)")
            XCTAssertEqual(totp(sha256Secret, .sha256).password(at: date), codes[1], "\(time)")
            XCTAssertEqual(totp(sha512Secret, .sha512).password(at: date), codes[2], "\(time)")
        }
    }

    func testTotpBeforeEpochHasNoPassword() {
        XCTAssertNil(totp(sha1Secret, .sha1).password(at: Date(timeIntervalSince1970: -1)))
    }

    func testHotpSuccessor() {
        let generator = OTPGenerator(factor: .counter(0), secret: sha1Secret, algorithm: .sha1, digits: 6)!
        XCTAssertEqual(generator.password(at: Date()), "755224")
        XCTAssertEqual(generator.successor().factor, .counter(1))
        XCTAssertEqual(generator.successor().password(at: Date()), "287082")
        XCTAssertEqual(totp(sha1Secret, .sha1).successor(), totp(sha1Secret, .sha1))
    }

    func testHotpSuccessorOfTheLargestCounterWrapsToZero() {
        let generator = OTPGenerator(factor: .counter(.max), secret: sha1Secret, algorithm: .sha1, digits: 6)!
        XCTAssertEqual(generator.successor().factor, .counter(0))
        XCTAssertEqual(generator.successor().password(at: Date()), "755224")
    }

    func testValidation() {
        XCTAssertNil(OTPGenerator(factor: .timer(period: 0), secret: sha1Secret, algorithm: .sha1, digits: 6))
        XCTAssertNil(OTPGenerator(factor: .timer(period: -1), secret: sha1Secret, algorithm: .sha1, digits: 6))
        XCTAssertNil(OTPGenerator(factor: .timer(period: .nan), secret: sha1Secret, algorithm: .sha1, digits: 6))
        for period in [0.5, 1e-11, .infinity, Double("1e400")!, 5e9] {
            XCTAssertNil(OTPGenerator(factor: .timer(period: period), secret: sha1Secret, algorithm: .sha1, digits: 6), "\(period)")
        }
        XCTAssertNotNil(OTPGenerator(factor: .timer(period: 1), secret: sha1Secret, algorithm: .sha1, digits: 6))
        XCTAssertNil(OTPGenerator(factor: .counter(0), secret: sha1Secret, algorithm: .sha1, digits: 5))
        XCTAssertNil(OTPGenerator(factor: .counter(0), secret: sha1Secret, algorithm: .sha1, digits: 9))
        XCTAssertNil(OTPGenerator(factor: .counter(0), secret: sha1Secret, algorithm: .sha1, digits: 6, representation: .steamguard))
        XCTAssertNotNil(OTPGenerator(factor: .counter(0), secret: sha1Secret, algorithm: .sha1, digits: 5, representation: .steamguard))
    }

    func testBase32Encode() {
        [("", ""), ("f", "MY======"), ("fo", "MZXQ===="), ("foo", "MZXW6==="), ("foob", "MZXW6YQ="), ("fooba", "MZXW6YTB"), ("foobar", "MZXW6YTBOI======")]
            .forEach { plain, encoded in
                XCTAssertEqual(Base32.encode(Data(plain.utf8)), encoded)
            }
    }

    func testBase32Decode() {
        [("", ""), ("MY======", "f"), ("MZXQ====", "fo"), ("MZXW6===", "foo"), ("MZXW6YQ=", "foob"), ("MZXW6YTB", "fooba"), ("MZXW6YTBOI======", "foobar")]
            .forEach { encoded, plain in
                XCTAssertEqual(Base32.decode(encoded), Data(plain.utf8), encoded)
            }
        XCTAssertEqual(Base32.decode("mzxw 6ytb-oi"), Data("foobar".utf8))
        XCTAssertEqual(Base32.decode("MZXW6YTBOIé"), Data())
        XCTAssertEqual(Base32.decode("M"), Data([0x60]))
    }

    private func totp(_ secret: Data, _ algorithm: OTPGenerator.Algorithm) -> OTPGenerator {
        OTPGenerator(factor: .timer(period: 30), secret: secret, algorithm: algorithm, digits: 8)!
    }
}
