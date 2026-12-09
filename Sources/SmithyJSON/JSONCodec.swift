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

    /// Creates a JSON codec.
    /// - Parameter usesJSONNameTrait: Whether member names are taken from the `jsonName` trait, when present.
    public init(usesJSONNameTrait: Bool) {
        self.usesJSONNameTrait = usesJSONNameTrait
    }

    public func makeSerializer() throws -> any ShapeSerializer {
        Serializer(usesJSONNameTrait: usesJSONNameTrait)
    }

    public func makeDeserializer(data: Data) throws -> any ShapeDeserializer {
        try Deserializer(usesJSONNameTrait: usesJSONNameTrait, data: data)
    }

    public var emptyRequest: Data? { Data("{}".utf8) }

    public var emptyResponse: Data? { Data("{}".utf8) }

    public var serializerMediaType: String? { "application/json" }

    public var deserializerMediaType: String? { "application/json" }
}
