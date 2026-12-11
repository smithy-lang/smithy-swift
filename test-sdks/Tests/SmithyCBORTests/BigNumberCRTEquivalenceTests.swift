//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import AwsCommonRuntimeKit
import Smithy
@testable import SmithyCBOR
import XCTest

/// Checks that `Smithy.BigInteger` and `Smithy.BigDecimal` behave exactly like the aws-crt-swift types they
/// replaced: the same inputs are accepted, they print the same text, and they compare equal in the same cases.
final class BigNumberCRTEquivalenceTests: XCTestCase {

    // MARK: - BigInteger

    func test_bigInteger_matchesCRT_forEdgeCases() throws {
        try assertBigIntegersMatch(Self.integerEdgeCases)
    }

    func test_bigInteger_matchesCRT_forRandomInputs() throws {
        var random = SeededRandom(seed: 0x1177)
        let inputs = (0..<20_000).map { _ in random.numberLikeString() } + (0..<5_000).map { _ in random.validInteger() }
        try assertBigIntegersMatch(inputs)
    }

    func test_bigInteger_matchesCRT_atTheMagnitudeLimit() throws {
        let limit = try twoToThe16384()
        let belowLimit = try decrementDecimal(limit)
        try assertBigIntegersMatch([
            limit, belowLimit, "-" + limit, "-" + belowLimit, "000" + belowLimit, "+" + belowLimit,
            String(repeating: "9", count: 4932), String(repeating: "9", count: 4933), String(repeating: "9", count: 4934),
            "1" + String(repeating: "0", count: 4932), String(repeating: "0", count: 10_000) + "1",
        ])
    }

    func test_bigInteger_equalityMatchesCRT() throws {
        var random = SeededRandom(seed: 0xB16)
        let pool = ["0", "-0", "+0", "000", "1", "01", "+1", "-1", "-01", "10", "100", "9223372036854775808"]
            + (0..<40).map { _ in random.validInteger(maxDigits: 3) }
        for lhs in pool {
            for rhs in pool {
                let native = try Smithy.BigInteger(lhs) == Smithy.BigInteger(rhs)
                let crt = try AwsCommonRuntimeKit.BigInteger(lhs) == AwsCommonRuntimeKit.BigInteger(rhs)
                XCTAssertEqual(native, crt, "\(lhs) == \(rhs)")
            }
        }
    }

    // MARK: - BigDecimal

    func test_bigDecimal_matchesCRT_forEdgeCases() throws {
        try assertBigDecimalsMatch(Self.integerEdgeCases + Self.decimalEdgeCases)
    }

    func test_bigDecimal_matchesCRT_forRandomInputs() throws {
        var random = SeededRandom(seed: 0xDEC)
        let inputs = (0..<20_000).map { _ in random.numberLikeString() } + (0..<5_000).map { _ in random.validDecimal() }
        try assertBigDecimalsMatch(inputs)
    }

    func test_bigDecimal_matchesCRT_atTheMantissaLimit() throws {
        let limit = try twoToThe16384()
        let belowLimit = try decrementDecimal(limit)
        let split = belowLimit.index(belowLimit.startIndex, offsetBy: 100)
        try assertBigDecimalsMatch([
            limit, belowLimit, limit + "e5", belowLimit + "e-5",
            "0." + belowLimit, "0." + limit, "000." + "000" + belowLimit,
            String(belowLimit[..<split]) + "." + String(belowLimit[split...]),
            "1." + String(repeating: "0", count: 4932), "1." + String(repeating: "0", count: 4931),
            "0." + String(repeating: "0", count: 10_000) + "1",
        ])
    }

    func test_bigDecimal_equalityMatchesCRT() throws {
        var random = SeededRandom(seed: 0xE0)
        let pool = ["0", "-0", "0.0", "0e1", "0e-1", "1.5", "1.50", "15e-1", "150e-2", "15E-1", "1.5e0", "-1.5",
                    "15e1", "150e0", "150", "1e-9223372036854775808", "10e-9223372036854775807"]
            + (0..<40).map { _ in random.validDecimal(maxDigits: 2, maxExponent: 3) }
        for lhs in pool {
            for rhs in pool {
                let native = try Smithy.BigDecimal(lhs) == Smithy.BigDecimal(rhs)
                let crt = try AwsCommonRuntimeKit.BigDecimal(lhs) == AwsCommonRuntimeKit.BigDecimal(rhs)
                XCTAssertEqual(native, crt, "\(lhs) == \(rhs)")
            }
        }
    }

    // MARK: - CBOR bridge

    func test_bigInteger_fromCRT_matchesParsingCRTText() throws {
        var random = SeededRandom(seed: 0xC0)
        let limit = try decrementDecimal(twoToThe16384())
        let inputs = Self.integerEdgeCases + (0..<5_000).map { _ in random.validInteger() } + [limit, "-" + limit]
        for input in inputs {
            guard let crt = try? AwsCommonRuntimeKit.BigInteger(input) else { continue }
            let bridged = try Smithy.BigInteger(crt: crt)
            let parsed = try Smithy.BigInteger(crt.toString())
            XCTAssertEqual(bridged, parsed, abbreviated(input))
            XCTAssertEqual(bridged.hashValue, parsed.hashValue, abbreviated(input))
            XCTAssertEqual(bridged.description, parsed.description, abbreviated(input))
            XCTAssertEqual(try bridged.crt(), crt, abbreviated(input))
        }
    }

    func test_bigDecimal_fromCRT_matchesParsingCRTText() throws {
        var random = SeededRandom(seed: 0xC1)
        let inputs = Self.integerEdgeCases + Self.decimalEdgeCases + (0..<5_000).map { _ in random.validDecimal() }
        for input in inputs {
            guard let crt = try? AwsCommonRuntimeKit.BigDecimal(input) else { continue }
            let bridged = try Smithy.BigDecimal(crt: crt)
            let parsed = try Smithy.BigDecimal(crt.toString())
            XCTAssertEqual(bridged, parsed, abbreviated(input))
            XCTAssertEqual(bridged.hashValue, parsed.hashValue, abbreviated(input))
            XCTAssertEqual(bridged.description, parsed.description, abbreviated(input))
            XCTAssertEqual(try bridged.crt(), crt, abbreviated(input))
        }
    }

    // MARK: - Corpus

    static let integerEdgeCases: [String] = [
        "", "+", "-", "++1", "--1", "+-1", "-+1", "0", "-0", "+0", "00", "-00", "007", "-007", "1", "-1", "+1",
        " 1", "1 ", "1\n", "\t1", "1_000", "1,000", "0x10", "1e3", "1.0", ".5", "5.", "١٢٣", "１２", "1\u{0}",
        "\u{0}1", "9223372036854775807", "-9223372036854775808", "18446744073709551615", "18446744073709551616",
        "-18446744073709551616", "340282366920938463463374607431768211456", String(repeating: "1", count: 1000),
    ]

    static let decimalEdgeCases: [String] = [
        "1.", ".1", "1..2", "1.2.3", "1e", "1e+", "1e-", "1E", "1e5", "1E5", "1e+5", "1E-5", "1e05", "1e00000000000000000000005",
        "1e5.0", "1.5e", "1.5e3", "-1.5e-3", "+1.5E+3", "1.50", "-1.50", "0.0", "-0.0", "-0.000", "0.001", "-0.001",
        "00.0100", "1ee5", "1e5e5", "1e 5", "1 e5", "1e5 ", "e5", "-e5", "1.e5", "1.5e-0", "0e0", "-0e-0",
        "1e9223372036854775807", "1e9223372036854775808", "1e-9223372036854775808", "1e-9223372036854775809",
        "1e18446744073709551615", "1e18446744073709551616", "1e99999999999999999999999",
        "1.5e-9223372036854775808", "1.5e-9223372036854775807", "1.55e-9223372036854775806",
        "1.5e9223372036854775807", "123.456e-9223372036854775805", "-0.0e-9223372036854775807",
        "0.5e-9223372036854775808",
    ]

    // MARK: - Helpers

    private func assertBigIntegersMatch(_ inputs: [String], file: StaticString = #filePath, line: UInt = #line) throws {
        for input in inputs {
            let native = try? Smithy.BigInteger(input)
            let crt = try? AwsCommonRuntimeKit.BigInteger(input)
            XCTAssertEqual(native == nil, crt == nil, "acceptance of \(abbreviated(input))", file: file, line: line)
            guard let native, let crt else { continue }
            XCTAssertEqual(try native.toString(), try crt.toString(), "\(abbreviated(input))", file: file, line: line)
            XCTAssertEqual(native.description, crt.description, "\(abbreviated(input))", file: file, line: line)
        }
    }

    private func assertBigDecimalsMatch(_ inputs: [String], file: StaticString = #filePath, line: UInt = #line) throws {
        for input in inputs {
            let native = try? Smithy.BigDecimal(input)
            let crt = try? AwsCommonRuntimeKit.BigDecimal(input)
            XCTAssertEqual(native == nil, crt == nil, "acceptance of \(abbreviated(input))", file: file, line: line)
            guard let native, let crt else { continue }
            XCTAssertEqual(try native.toString(), try crt.toString(), "\(abbreviated(input))", file: file, line: line)
            XCTAssertEqual(native.description, crt.description, "\(abbreviated(input))", file: file, line: line)
        }
    }

    private func abbreviated(_ input: String) -> String {
        input.count <= 60 ? "\"\(input)\"" : "\"\(input.prefix(30))…\(input.suffix(20))\" (\(input.count) chars)"
    }

    /// The digits of 2^16384, computed independently of the implementation under test.
    private func twoToThe16384() throws -> String {
        // Little-endian limbs of base 10^4.  Multiply 1 by 2^16, 1024 times.
        var limbs: [UInt64] = [1]
        for _ in 0..<1024 {
            var carry: UInt64 = 0
            for index in limbs.indices {
                let product = limbs[index] * 65536 + carry
                limbs[index] = product % 10_000
                carry = product / 10_000
            }
            while carry > 0 {
                limbs.append(carry % 10_000)
                carry /= 10_000
            }
        }
        let text = String(limbs.last!) + limbs.dropLast().reversed().map {
            let chunk = String($0)
            return String(repeating: "0", count: 4 - chunk.count) + chunk
        }.joined()
        XCTAssertEqual(text.count, 4933)
        XCTAssertTrue(text.hasPrefix("118973149535723176"))
        return text
    }

    private func decrementDecimal(_ digits: String) throws -> String {
        var bytes = Array(digits.utf8)
        var index = bytes.count - 1
        while bytes[index] == UInt8(ascii: "0") {
            bytes[index] = UInt8(ascii: "9")
            index -= 1
        }
        bytes[index] -= 1
        return String(decoding: bytes, as: UTF8.self)
    }
}

/// A deterministic generator, so a failure can be reproduced.
private struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        // SplitMix64
        state &+= 0x9E3779B97F4A7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        return value ^ (value >> 31)
    }

    /// A short string drawn mostly from the characters of the number grammar.
    mutating func numberLikeString() -> String {
        let alphabet: [Character] = Array("0123456789000+-.eE") + [" ", "x", "\u{0}", "٣", "_"]
        let length = Int.random(in: 0...12, using: &self)
        return String((0..<length).map { _ in alphabet.randomElement(using: &self)! })
    }

    mutating func validInteger(maxDigits: Int = 40) -> String {
        sign() + digits(count: Int.random(in: 1...maxDigits, using: &self))
    }

    mutating func validDecimal(maxDigits: Int = 40, maxExponent: Int64 = .max) -> String {
        var text = sign() + digits(count: Int.random(in: 1...maxDigits, using: &self))
        if Bool.random(using: &self) {
            text += "." + digits(count: Int.random(in: 1...maxDigits, using: &self))
        }
        if Bool.random(using: &self) {
            text += ["e", "E"].randomElement(using: &self)! + sign()
            let exponent: Int64 = Bool.random(using: &self)
                ? Int64.random(in: 0...min(maxExponent, 30), using: &self)
                : Int64.random(in: max(0, maxExponent - 50)...maxExponent, using: &self)
            text += String(exponent)
        }
        return text
    }

    private mutating func sign() -> String {
        ["", "", "-", "+"].randomElement(using: &self)!
    }

    private mutating func digits(count: Int) -> String {
        // Leading and trailing zeros are common, to exercise trimming and scale.
        String((0..<count).map { _ in Array("00123456789").randomElement(using: &self)! })
    }
}
