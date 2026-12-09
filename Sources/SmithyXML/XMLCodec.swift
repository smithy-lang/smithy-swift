//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import struct Foundation.Data
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.Codec
import struct SmithySerialization.SerializerError
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.ShapeDeserializer
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.ShapeSerializer

/// A codec for XML.
///
/// Only deserialization is supported at this time; `makeSerializer()` throws.
@_spi(SchemaBasedSerde)
public struct XMLCodec: Codec {

    /// The name of a child of the root element that wraps the shape, if any.
    ///
    /// When set, deserializers read from the first child of the root element with this name, instead of from
    /// the root element itself.  If there is no such child, the deserializer reads as an empty structure.
    /// For example, an awsQuery output is wrapped in `<OperationNameResponse><OperationNameResult>`,
    /// so its wrapper element name is `OperationNameResult`.
    public let wrapperElementName: String?

    /// Creates an XML codec.
    /// - Parameter wrapperElementName: The name of a child of the root element that wraps the shape, if any.
    public init(wrapperElementName: String? = nil) {
        self.wrapperElementName = wrapperElementName
    }

    public func makeSerializer() throws -> any ShapeSerializer {
        throw SerializerError("XML serialization is not supported")
    }

    public func makeDeserializer(data: Data) throws -> any ShapeDeserializer {
        let deserializer = try Deserializer(data: data)
        guard let wrapperElementName else { return deserializer }
        return try deserializer.child(named: wrapperElementName)
    }
}
