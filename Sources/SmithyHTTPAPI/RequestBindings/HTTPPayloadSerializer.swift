//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import struct Foundation.Data
import struct Foundation.Date
import enum Smithy.ByteStream
@_spi(SchemaBasedSerde)
import class Smithy.MediaTypeTrait
@_spi(SchemaBasedSerde)
import class Smithy.Schema
import protocol Smithy.SmithyDocument
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.Codec
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.NoOpByDefaultShapeSerializer
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.SerializableStruct
@_spi(SchemaBasedSerde)
import struct SmithySerialization.SerializerError
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.ShapeSerializer

@_spi(SchemaBasedSerde)
public final class HTTPPayloadSerializer: NoOpByDefaultShapeSerializer {
    public var data: Data?
    public var mediaType: String?
    private let codec: any Codec

    /// Creates a serializer for an HTTP payload.
    ///
    /// The data & media type are set when the payload member is written.  If the payload member is not set,
    /// both are `nil`; what a request sends in that case is up to the protocol.
    /// - Parameter codec: The codec used to write a structure, union or document payload.
    public init(codec: any Codec) {
        self.codec = codec
    }

    public func writeStruct<S: SerializableStruct>(_ schema: Schema, _ value: S) throws {
        let serializer = try codec.makeSerializer()
        try serializer.writeStruct(codec.writesPayloadWithMemberSchema ? schema : schema.target!, value)
        mediaType = serializer.mediaType
        self.data = try serializer.data
    }

    public func writeDocument(_ schema: Schema, _ value: any SmithyDocument) throws {
        let serializer = try codec.makeSerializer()
        try serializer.writeDocument(schema.target!, value)
        mediaType = serializer.mediaType
        self.data = try serializer.data
    }

    public func writeString(_ schema: Schema, _ value: String) throws {
        self.data = Data(value.utf8)
        if let mediaType = schema.getTrait(MediaTypeTrait.self)?.type {
            self.mediaType = mediaType
        } else {
            self.mediaType = "text/plain"
        }
    }

    public func writeBlob(_ schema: Schema, _ value: Data) throws {
        self.data = value
        if let mediaType = schema.getTrait(MediaTypeTrait.self)?.type {
            self.mediaType = mediaType
        } else {
            self.mediaType = "application/octet-stream"
        }
    }
}
