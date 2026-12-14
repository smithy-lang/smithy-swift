//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
import class AwsCommonRuntimeKit.CBORDecoder
import class AwsCommonRuntimeKit.CBOREncoder
import enum AwsCommonRuntimeKit.CBORType
@_spi(SchemaBasedSerde) import Smithy
@_spi(SchemaBasedSerde) import SmithyCBOR
@_spi(SchemaBasedSerde) import SmithySerialization
@_spi(SchemaBasedSerde) import BigNumTestSDK

/// Tests that `bigInteger` and `bigDecimal` values are written to and read from CBOR as bignums (tags 2 & 3)
/// and decimal fractions (tag 4).
final class BigNumberTests: XCTestCase {

    private let bigInteger = "123456789012345678901234567890"

    // MARK: - Serialization

    func test_writeBigInteger_writesBignumForValueBeyondUInt64() throws {
        let decoded = try serialize(BigNumBodyInput(bigInteger: BigInteger(bigInteger)))

        XCTAssertEqual(decoded, .map(["bigInteger": try cborBigInteger(bigInteger)]))
    }

    func test_writeBigDecimal_writesDecimalFraction() throws {
        let decoded = try serialize(BigNumBodyInput(bigDecimal: BigDecimal("0.100000000000000000000001")))

        XCTAssertEqual(decoded, .map(["bigDecimal": try cborBigDecimal("0.100000000000000000000001")]))
    }

    // MARK: - Deserialization

    func test_readBigInteger_readsBignumBeyondUInt64() throws {
        let output = try deserialize(memberName: "bigInteger", try cborBigInteger(bigInteger))

        XCTAssertEqual(output.bigInteger, try BigInteger(bigInteger))
    }

    // A bignum's magnitude is a byte string, which RFC 8949 allows to be sent in indefinite-length chunks.  The CRT
    // decoder doesn't read these yet: aws-c-common reads the magnitude with `aws_cbor_decoder_pop_next_bytes_val`,
    // which accepts only a definite-length byte string.  Re-enable these tests once it does.
    //
    // func test_readBigInteger_readsBignumWithIndefiniteLengthMagnitude() throws {
    //     // tag 2, then an indefinite-length byte string of the chunks 0x01 and 0x02
    //     let output = try deserialize(memberName: "bigInteger", bytes: [0xc2, 0x5f, 0x41, 0x01, 0x41, 0x02, 0xff])
    //
    //     XCTAssertEqual(output.bigInteger, try BigInteger("258"))
    // }
    //
    // func test_readBigInteger_readsNegativeBignumWithIndefiniteLengthMagnitude() throws {
    //     // tag 3, then an indefinite-length byte string of the chunks 0x01, empty, and 0x02: -1 - 0x0102
    //     let output = try deserialize(
    //         memberName: "bigInteger",
    //         bytes: [0xc3, 0x5f, 0x41, 0x01, 0x40, 0x41, 0x02, 0xff]
    //     )
    //
    //     XCTAssertEqual(output.bigInteger, try BigInteger("-259"))
    // }

    func test_readBigInteger_readsUnsignedInteger() throws {
        let output = try deserialize(memberName: "bigInteger", .uint(UInt64.max))

        XCTAssertEqual(output.bigInteger, try BigInteger("18446744073709551615"))
    }

    func test_readBigInteger_readsNegativeInteger() throws {
        let output = try deserialize(memberName: "bigInteger", .int(-42))

        XCTAssertEqual(output.bigInteger, try BigInteger("-42"))
    }

    func test_readBigInteger_throwsForText() throws {
        XCTAssertThrowsError(try deserialize(memberName: "bigInteger", .text("12")))
    }

    func test_readBigInteger_throwsForDouble() throws {
        XCTAssertThrowsError(try deserialize(memberName: "bigInteger", .double(1.5)))
    }

    func test_readBigDecimal_readsDecimalFractionWithMoreDigitsThanDoubleCanHold() throws {
        let output = try deserialize(
            memberName: "bigDecimal",
            try cborBigDecimal("100000000000000000000001.0")
        )

        XCTAssertEqual(output.bigDecimal, try BigDecimal("100000000000000000000001.0"))
    }

    func test_readBigDecimal_readsInteger() throws {
        XCTAssertEqual(
            try deserialize(memberName: "bigDecimal", .uint(7)).bigDecimal,
            try BigDecimal("7")
        )
        XCTAssertEqual(
            try deserialize(memberName: "bigDecimal", .int(-7)).bigDecimal,
            try BigDecimal("-7")
        )
    }

    func test_readBigDecimal_readsNegativeIntegersBelowInt64() throws {
        // major type 1 holds negative integers down to -2^64, which is beyond Int64
        let cases: [(bytes: [UInt8], value: String)] = [
            ([0x3b, 0x7f, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff], "-9223372036854775808"),
            ([0x3b, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00], "-9223372036854775809"),
            ([0x3b, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff], "-18446744073709551616"),
        ]
        for (bytes, value) in cases {
            XCTAssertEqual(
                try deserialize(memberName: "bigDecimal", bytes: bytes).bigDecimal,
                try BigDecimal(value),
                value
            )
        }
    }

    func test_readBigDecimal_readsBignum() throws {
        let output = try deserialize(memberName: "bigDecimal", try cborBigInteger(bigInteger))

        XCTAssertEqual(output.bigDecimal, try BigDecimal(bigInteger))
    }

    func test_readBigDecimal_readsDouble() throws {
        let output = try deserialize(memberName: "bigDecimal", .double(1.5))

        XCTAssertEqual(output.bigDecimal, try BigDecimal("1.5"))
    }

    func test_readBigDecimal_throwsForText() throws {
        XCTAssertThrowsError(try deserialize(memberName: "bigDecimal", .text("1.5")))
    }

    func test_readBigDecimal_namesTheMemberWhenADecimalFractionIsMalformed() throws {
        // a decimal fraction whose exponent doesn't fit in an Int64
        let encoder = try CBOREncoder()
        encoder.encode(.map_start(1))
        encoder.encode(.text("bigDecimal"))
        encoder.encode(.tag(4))
        encoder.encode(.array_start(2))
        encoder.encode(.uint(UInt64(Int64.max) + 1))
        encoder.encode(.uint(1))

        XCTAssertThrowsError(
            try BigNumBodyOutput.deserialize(SmithyCBOR.Deserializer(data: Data(encoder.getEncoded())))
        ) { error in
            XCTAssertTrue("\(error)".contains("could not be read as a decimal"), "\(error)")
        }
    }

    func test_readBigNumbers_roundTripsThroughSerializerAndDeserializer() throws {
        let input = BigNumBodyInput(
            bigDecimal: try BigDecimal("-0.100000000000000000000001"),
            bigInteger: try BigInteger(bigInteger),
            list: [try BigInteger("1"), try BigInteger("-\(bigInteger)")],
            map: ["a": try BigDecimal("1.50")],
            nested: BigNumClientTypes.BigNumNested(bigInteger: try BigInteger("-9")),
            requiredBigDecimal: try BigDecimal("2.5"),
            requiredBigInteger: try BigInteger("7"),
            union: .bigdecimal(try BigDecimal("3.25"))
        )
        let serializer = try SmithyCBOR.Serializer()
        try input.serialize(serializer)

        let output = try BigNumBodyOutput.deserialize(SmithyCBOR.Deserializer(data: try XCTUnwrap(serializer.data)))

        XCTAssertEqual(output.bigDecimal, input.bigDecimal)
        XCTAssertEqual(output.bigInteger, input.bigInteger)
        XCTAssertEqual(output.list, input.list)
        XCTAssertEqual(output.map, input.map)
        XCTAssertEqual(output.nested?.bigInteger, input.nested?.bigInteger)
        XCTAssertEqual(output.requiredBigDecimal, input.requiredBigDecimal)
        XCTAssertEqual(output.requiredBigInteger, input.requiredBigInteger)
        XCTAssertEqual(output.defaultBigDecimal, input.defaultBigDecimal)
        XCTAssertEqual(output.defaultBigInteger, input.defaultBigInteger)
        guard case .bigdecimal(let unionValue) = output.union else { return XCTFail("Expected bigDecimal union member") }
        XCTAssertEqual(unionValue, try BigDecimal("3.25"))
    }

    func test_skipValue_skipsBignumsInUnknownMembers() throws {
        let encoder = try CBOREncoder()
        encoder.encode(.map_start(2))
        encoder.encode(.text("unknownBignum"))
        encoder.encode(try cborBigInteger(bigInteger))
        encoder.encode(.text("bigInteger"))
        encoder.encode(.uint(5))

        let output = try BigNumBodyOutput.deserialize(SmithyCBOR.Deserializer(data: Data(encoder.getEncoded())))

        XCTAssertEqual(output.bigInteger, try BigInteger("5"))
    }

    // MARK: - Private methods

    private func serialize(_ input: BigNumBodyInput) throws -> CBORType {
        var input = input
        input.defaultBigInteger = nil
        input.defaultBigDecimal = nil
        let subject = try SmithyCBOR.Serializer()
        try input.serialize(subject)
        return try CBORDecoder(data: Array(try XCTUnwrap(subject.data))).popNext()
    }

    private func deserialize(memberName: String, _ value: CBORType) throws -> BigNumBodyOutput {
        let encoder = try CBOREncoder()
        encoder.encode(.map_start(1))
        encoder.encode(.text(memberName))
        encoder.encode(value)
        return try BigNumBodyOutput.deserialize(SmithyCBOR.Deserializer(data: Data(encoder.getEncoded())))
    }

    /// Deserializes a map of one member whose value is the encoded CBOR item `bytes`, for encodings that
    /// `CBOREncoder` doesn't write.
    private func deserialize(memberName: String, bytes: [UInt8]) throws -> BigNumBodyOutput {
        let name = Array(memberName.utf8)
        precondition(name.count < 24, "the member name must fit in the initial byte of a text string")
        let data = Data([0xa1, 0x60 + UInt8(name.count)] + name + bytes)
        return try BigNumBodyOutput.deserialize(SmithyCBOR.Deserializer(data: data))
    }
}
