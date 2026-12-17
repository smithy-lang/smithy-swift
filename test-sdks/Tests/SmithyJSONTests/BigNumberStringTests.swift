//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
@_spi(SchemaBasedSerde) import Smithy
@_spi(SchemaBasedSerde) import SmithyJSON
@_spi(SchemaBasedSerde) import SmithySerialization
@_spi(SchemaBasedSerde) import BigNumTestSDK

/// Tests that `bigInteger` and `bigDecimal` values are written to & read from JSON strings when the codec uses
/// strings for them, as `rpcv2Json` does.
final class BigNumberStringTests: XCTestCase {

    private let bigInteger = "123456789012345678901234567890"

    // MARK: - Serialization

    func test_writeBigInteger_writesAString() throws {
        XCTAssertEqual(
            try serialize(BigNumBodyInput(bigInteger: BigInteger("-\(bigInteger)"))),
            #"{"bigInteger":"-\#(bigInteger)"}"#
        )
    }

    func test_writeBigDecimal_writesAStringThatKeepsScale() throws {
        let cases: [(value: String, text: String)] = [
            ("0", "0"),
            ("1.5", "1.5"),
            ("1.50", "1.50"),
            ("-0.25", "-0.25"),
            ("0.100000000000000000000001", "0.100000000000000000000001"),
            ("100000000000000000000001.0", "100000000000000000000001.0"),
            ("1e-6", "0.000001"),
            ("1e-7", "1E-7"),
            ("123e-9", "1.23E-7"),
            ("0e-2", "0.00"),
            ("1500", "1500"),
            ("15e2", "1.5E+3"),
            ("-12e5000", "-1.2E+5001"),
            ("12e9223372036854775807", "12E+9223372036854775807"),
        ]
        for (value, text) in cases {
            let json = try serialize(BigNumBodyInput(bigDecimal: BigDecimal(value)))
            XCTAssertEqual(json, #"{"bigDecimal":"\#(text)"}"#, value)
            XCTAssertEqual(try deserialize(json).bigDecimal, try BigDecimal(value), value)
        }
    }

    func test_writeBigNumbers_writesStringsInCollectionsAndUnions() throws {
        let input = BigNumBodyInput(
            list: [try BigInteger("1"), try BigInteger(bigInteger)],
            map: ["a": try BigDecimal("0.5")],
            nested: BigNumClientTypes.BigNumNested(bigInteger: try BigInteger("-9")),
            union: .bigdecimal(try BigDecimal("3.25"))
        )

        XCTAssertEqual(
            try serialize(input),
            #"{"list":["1","\#(bigInteger)"],"map":{"a":"0.5"},"nested":{"bigInteger":"-9"},"# +
            #""union":{"bigDecimal":"3.25"}}"#
        )
    }

    // MARK: - Deserialization

    func test_readBigNumbers_readsStringsWithEveryDigit() throws {
        let output = try deserialize(#"{"bigInteger":"-\#(bigInteger)","bigDecimal":"-0.100000000000000000000001"}"#)

        XCTAssertEqual(output.bigInteger, try BigInteger("-\(bigInteger)"))
        XCTAssertEqual(output.bigDecimal, try BigDecimal("-0.100000000000000000000001"))
    }

    func test_readBigNumbers_readsNumbersToo() throws {
        let output = try deserialize(#"{"bigInteger":42,"bigDecimal":1.5}"#)

        XCTAssertEqual(output.bigInteger, try BigInteger("42"))
        XCTAssertEqual(output.bigDecimal, try BigDecimal("1.5"))
    }

    func test_readBigInteger_acceptsOnlyTheRPCv2JSONGrammar() throws {
        for text in ["0", "-0", "7", "-7", bigInteger] {
            XCTAssertNoThrow(try deserialize(#"{"bigInteger":"\#(text)"}"#), text)
        }
        for text in ["", "-", "+7", "07", "-07", "1.0", "1e3", " 1", "1 ", "0x1", "abc"] {
            XCTAssertThrowsError(try deserialize(#"{"bigInteger":"\#(text)"}"#), text)
        }
    }

    func test_readBigDecimal_acceptsOnlyTheRPCv2JSONGrammar() throws {
        for text in ["0", "-0.5", "1.50", "1e3", "1E3", "1.5e+3", "1.5E-3", "0.0001"] {
            XCTAssertNoThrow(try deserialize(#"{"bigDecimal":"\#(text)"}"#), text)
        }
        for text in ["", "-", "+1.5", "01.5", ".5", "1.", "1.e3", "1e", "1e+", "1.5.5", " 1.5", "NaN", "Infinity"] {
            XCTAssertThrowsError(try deserialize(#"{"bigDecimal":"\#(text)"}"#), text)
        }
    }

    // MARK: - Private methods

    private func serialize(_ input: BigNumBodyInput) throws -> String {
        // Omit the defaulted members
        var input = input
        input.defaultBigInteger = nil
        input.defaultBigDecimal = nil
        let subject = try codec.makeSerializer()
        try input.serialize(subject)
        return String(data: try subject.data ?? Data(), encoding: .utf8) ?? ""
    }

    private func deserialize(_ json: String) throws -> BigNumBodyOutput {
        try BigNumBodyOutput.deserialize(codec.makeDeserializer(data: Data(json.utf8)))
    }

    private var codec: JSONCodec { JSONCodec(usesJSONNameTrait: true, usesStringsForBigNumbers: true) }
}
