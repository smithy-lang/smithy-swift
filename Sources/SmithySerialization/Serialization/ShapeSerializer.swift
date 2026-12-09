//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import struct Foundation.Data
import struct Foundation.Date
import class Smithy.BigDecimal
import class Smithy.BigInteger
import enum Smithy.ByteStream
@_spi(SchemaBasedSerde)
import enum Smithy.Prelude
@_spi(SchemaBasedSerde)
import class Smithy.Schema
import protocol Smithy.SmithyDocument

@_spi(SchemaBasedSerde)
public protocol ShapeSerializer {
    func writeStruct<S: SerializableStruct>(_ schema: Schema, _ value: S) throws
    func writeList<E>(_ schema: Schema, _ value: [E], _ consumer: WriteValueConsumer<E>) throws
    func writeMap<V>(_ schema: Schema, _ value: [String: V], _ consumer: WriteValueConsumer<V>) throws
    func writeBoolean(_ schema: Schema, _ value: Bool) throws
    func writeByte(_ schema: Schema, _ value: Int8) throws
    func writeShort(_ schema: Schema, _ value: Int16) throws
    func writeInteger(_ schema: Schema, _ value: Int32) throws
    func writeLong(_ schema: Schema, _ value: Int64) throws
    func writeFloat(_ schema: Schema, _ value: Float) throws
    func writeDouble(_ schema: Schema, _ value: Double) throws
    func writeBigInteger(_ schema: Schema, _ value: BigInteger) throws
    func writeBigDecimal(_ schema: Schema, _ value: BigDecimal) throws
    func writeString(_ schema: Schema, _ value: String) throws
    func writeBlob(_ schema: Schema, _ value: Data) throws
    func writeTimestamp(_ schema: Schema, _ value: Date) throws
    func writeDocument(_ schema: Schema, _ value: any SmithyDocument) throws
    func writeNull(_ schema: Schema) throws
    func writeDataStream(_ schema: Schema, _ value: ByteStream) throws
    func writeEventStream<E: SerializableStruct & Sendable>(
        _ schema: Schema,
        _ value: AsyncThrowingStream<E, any Error>
    ) throws

    var data: Data? { get throws }

    var mediaType: String? { get }
}

@_spi(SchemaBasedSerde)
public extension ShapeSerializer {

    /// Writes a Smithy enum.
    /// - Parameters:
    ///   - schema: The schema for the Smithy Enum.
    ///   - value: The enum value to be written.
    func writeEnum<T: RawRepresentable>(_ schema: Schema, _ value: T) throws where T.RawValue == String {
        try writeString(schema, value.rawValue)
    }

    /// Writes an Smithy IntEnum.
    /// - Parameters:
    ///   - schema: The schema for the Smithy IntEnum.
    ///   - value: The enum value to be written.
    func writeIntEnum<T: RawRepresentable>(_ schema: Schema, _ value: T) throws where T.RawValue == Int {
        try writeInteger(schema, Numerics.int32(value.rawValue))
    }

    /// Write a sparse list.
    ///
    /// Generated code will call this method when the list has the sparse trait.
    /// - Parameters:
    ///   - schema: The member schema targeting the list.
    ///   - value: The sparse list to be written.
    ///   - consumer: The `WriteValueConsumer` for the non-optional element type.
    func writeSparseList<E>(_ schema: Schema, _ value: [E?], _ consumer: WriteValueConsumer<E>) throws {
        try writeList(schema, value) { element, serializer in
            if let element {
                try consumer(element, serializer)
            } else {
                try serializer.writeNull(schema.resolveTarget.member)
            }
        }
    }

    /// Write a sparse map.
    ///
    /// Generated code will call this method when the map has the sparse trait.
    /// - Parameters:
    ///   - schema: The member schema targeting the map.
    ///   - value: The sparse map to be written.
    ///   - consumer: The `WriteValueConsumer` for the non-optional element type.
    func writeSparseMap<V>(_ schema: Schema, _ value: [String: V?], _ consumer: WriteValueConsumer<V>) throws {
        try writeMap(schema, value) { element, serializer in
            if let element {
                try consumer(element, serializer)
            } else {
                try serializer.writeNull(schema.resolveTarget.value)
            }
        }
    }

    /// Write a Smithy document.
    ///
    /// Based on the type of the document, the contents are written using the appropriate `write...` method for its contents.
    /// - Parameters:
    ///   - schema: The schema for the document.
    ///   - value: The document to be written
    func writeDocument(_ schema: Schema, _ value: any SmithyDocument) throws {
        switch value.type {
        case .blob:
            try writeBlob(schema, value.asBlob())
        case .boolean:
            try writeBoolean(schema, value.asBoolean())
        case .string:
            try writeString(schema, value.asString())
        case .timestamp:
            try writeTimestamp(schema, value.asTimestamp())
        case .byte:
            try writeByte(schema, value.asByte())
        case .short:
            try writeShort(schema, value.asShort())
        case .integer:
            try writeInteger(schema, Numerics.int32(value.asInteger()))
        case .long:
            try writeLong(schema, Int64(value.asLong()))
        case .float:
            try writeFloat(schema, value.asFloat())
        case .double:
            try writeDouble(schema, value.asDouble())
        case .bigDecimal:
            let double = try value.asBigDecimal()
            guard double.isFinite else {
                try writeDouble(schema, double)
                return
            }
            let text = "\(double)"
            try writeBigDecimal(schema, BigDecimal(text.hasSuffix(".0") ? String(text.dropLast(2)) : text))
        case .bigInteger:
            try writeBigInteger(schema, BigInteger("\(value.asBigInteger())"))
        case .list, .set:
            let listMemberSchema = schema.member
            try writeList(schema, value.asList()) { element, serializer in
                try serializer.writeDocument(listMemberSchema, element)
            }
        case .map:
            let mapValueSchema = schema.value
            try writeMap(schema, value.asStringMap()) { value, serializer in
                try serializer.writeDocument(mapValueSchema, value)
            }
        case .document, .enum, .intEnum, .structure, .union, .member, .service, .resource, .operation:
            throw SerializerError("Unsupported or invalid document type: \(value.type)")
        }
    }

    func writeDataStream(_ schema: Schema, _ value: ByteStream) throws {
        // by default, do nothing
    }

    func writeEventStream<E: SerializableStruct & Sendable>(
        _ schema: Schema,
        _ value: AsyncThrowingStream<E, any Error>
    ) throws {
        // by default, do nothing
    }
}

@_spi(SchemaBasedSerde)
extension Schema {

    var resolveTarget: Schema {
        if let target {
            return target
        } else {
            return self
        }
    }
}
