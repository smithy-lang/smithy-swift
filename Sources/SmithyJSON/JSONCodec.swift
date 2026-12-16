//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import struct Foundation.Data
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.Codec
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.ShapeDeserializer
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.ShapeSerializer

/// A codec for JSON.
@_spi(SchemaBasedSerde)
public struct JSONCodec: Codec {

    /// Whether member names are taken from the `jsonName` trait, when present.
    ///
    /// `restJson1` uses the `jsonName` trait; `awsJson1_0` & `awsJson1_1` do not.
    public let usesJSONNameTrait: Bool

    /// Whether `bigInteger` and `bigDecimal` values are written as JSON strings instead of JSON numbers.
    ///
    /// `rpcv2Json` writes them as strings, so that a reader that parses JSON numbers into a `Double` cannot lose
    /// precision.  When this is set, the deserializer reads them from either form, and requires a string to match
    /// the `rpcv2Json` grammar for its type.
    public let usesStringsForBigNumbers: Bool

    /// Whether the `timestampFormat` trait is ignored, so that every timestamp is written and read as epoch-seconds.
    ///
    /// `rpcv2Json` ignores the trait.
    public let ignoresTimestampFormatTrait: Bool

    /// Creates a JSON codec.
    /// - Parameters:
    ///   - usesJSONNameTrait: Whether member names are taken from the `jsonName` trait, when present.
    ///   - usesStringsForBigNumbers: Whether `bigInteger` and `bigDecimal` values are written as JSON strings.
    ///   - ignoresTimestampFormatTrait: Whether every timestamp is epoch-seconds, regardless of the
    ///     `timestampFormat` trait.
    public init(
        usesJSONNameTrait: Bool,
        usesStringsForBigNumbers: Bool = false,
        ignoresTimestampFormatTrait: Bool = false
    ) {
        self.usesJSONNameTrait = usesJSONNameTrait
        self.usesStringsForBigNumbers = usesStringsForBigNumbers
        self.ignoresTimestampFormatTrait = ignoresTimestampFormatTrait
    }

    public func makeSerializer() throws -> any ShapeSerializer {
        Serializer(
            usesJSONNameTrait: usesJSONNameTrait,
            usesStringsForBigNumbers: usesStringsForBigNumbers,
            ignoresTimestampFormatTrait: ignoresTimestampFormatTrait
        )
    }

    public func makeDeserializer(data: Data) throws -> any ShapeDeserializer {
        try Deserializer(
            usesJSONNameTrait: usesJSONNameTrait,
            usesStringsForBigNumbers: usesStringsForBigNumbers,
            ignoresTimestampFormatTrait: ignoresTimestampFormatTrait,
            data: data
        )
    }

    public var emptyRequest: Data? { Data("{}".utf8) }

    public var emptyResponse: Data? { Data("{}".utf8) }

    public var serializerMediaType: String? { "application/json" }

    public var deserializerMediaType: String? { "application/json" }
}
