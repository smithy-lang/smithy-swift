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
@_spi(SchemaBasedSerde) import AWSJSONTestSDK

/// Tests that every timestamp is epoch-seconds when the codec ignores the `timestampFormat` trait, as `rpcv2Json`
/// does.
final class IgnoredTimestampFormatTests: XCTestCase {

    private let codec = JSONCodec(usesJSONNameTrait: false, ignoresTimestampFormatTrait: true)
    private let date = Date(timeIntervalSince1970: 946845296)

    func test_writeTimestamp_writesEpochSecondsForEveryFormat() throws {
        let input = SerdeOperationInput(
            dateTimeTimestamp: date,
            epochSecondsTimestamp: date,
            httpDateTimestamp: date
        )
        let subject = try codec.makeSerializer()
        try input.serialize(subject)

        let json = try XCTUnwrap(String(data: try subject.data ?? Data(), encoding: .utf8))
        XCTAssertTrue(json.contains(#""dateTimeTimestamp":946845296"#), json)
        XCTAssertTrue(json.contains(#""httpDateTimestamp":946845296"#), json)
        XCTAssertTrue(json.contains(#""epochSecondsTimestamp":946845296"#), json)
    }

    func test_readTimestamp_readsEpochSecondsForEveryFormat() throws {
        let json = #"{"dateTimeTimestamp":946845296,"httpDateTimestamp":946845296,"epochSecondsTimestamp":946845296}"#
        let output = try SerdeOperationOutput.deserialize(codec.makeDeserializer(data: Data(json.utf8)))

        XCTAssertEqual(output.dateTimeTimestamp, date)
        XCTAssertEqual(output.httpDateTimestamp, date)
        XCTAssertEqual(output.epochSecondsTimestamp, date)
    }

    func test_readTimestamp_rejectsAFormattedString() throws {
        let json = #"{"dateTimeTimestamp":"2000-01-02T20:34:56Z"}"#

        XCTAssertThrowsError(try SerdeOperationOutput.deserialize(codec.makeDeserializer(data: Data(json.utf8))))
    }
}
