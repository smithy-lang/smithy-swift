//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import class AwsCommonRuntimeKit.CBORDecoder
import enum AwsCommonRuntimeKit.CBORType
import struct Foundation.Data
import struct Foundation.Date
import struct Smithy.BigDecimal
import struct Smithy.BigInteger
@_spi(SchemaBasedSerde)
import class Smithy.Schema
import protocol Smithy.SmithyDocument
@_spi(SchemaBasedSerde)
import struct SmithySerialization.DecodedNull
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.DeserializableStruct
@_spi(SchemaBasedSerde)
import typealias SmithySerialization.ReadValueConsumer
import struct SmithySerialization.SerializerError
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.ShapeDeserializer

@_spi(SchemaBasedSerde)
public class Deserializer: ShapeDeserializer {
    let decoder: CBORDecoder

    // Depth measurement to prevent stack overflow
    var depth = 0
    let maxDepth = 128

    public init(data: Data) throws {
        // Substitute an empty map if data is empty
        let resolvedData = data.isEmpty ? Data([0xBF, 0xFF]) : data
        self.decoder = try CBORDecoder(data: Array(resolvedData), rollupCollections: false)
    }

    public func readBoolean(_ schema: Schema) throws -> Bool {
        guard decoder.hasNext() else {
            throw CBORDecoderError("member \(schema.id) ended unexpectedly")
        }
        try nullCheck()
        let next = try decoder.popNext()
        guard case .bool(let value) = next else {
            throw CBORDecoderError("member \(schema.id) expected .bool but got \(next) instead")
        }
        return value
    }

    public func readBlob(_ schema: Schema) throws -> Data {
        guard decoder.hasNext() else {
            throw CBORDecoderError("member \(schema.id) ended unexpectedly")
        }
        try nullCheck()
        let next = try decoder.popNext()
        guard case .bytes(let value) = next else {
            throw CBORDecoderError("member \(schema.id) expected .bytes but got \(next) instead")
        }
        return value
    }

    public func readByte(_ schema: Schema) throws -> Int8 {
        guard decoder.hasNext() else {
            throw CBORDecoderError("member \(schema.id) ended unexpectedly")
        }
        try nullCheck()
        let next = try decoder.popNext()
        switch next {
        case .int(let value):
            guard let int8 = Int8(exactly: value) else { throw CBORDecoderError("value \(value) overflows Int8") }
            return int8
        case .uint(let value):
            guard let int8 = Int8(exactly: value) else { throw CBORDecoderError("value \(value) overflows Int8") }
            return int8
        default:
            throw CBORDecoderError("member \(schema.id) expected .int or .uint but got \(next) instead")
        }
    }

    public func readShort(_ schema: Schema) throws -> Int16 {
        guard decoder.hasNext() else {
            throw CBORDecoderError("member \(schema.id) ended unexpectedly")
        }
        try nullCheck()
        let next = try decoder.popNext()
        switch next {
        case .int(let value):
            guard let int16 = Int16(exactly: value) else { throw CBORDecoderError("value \(value) overflows Int16") }
            return int16
        case .uint(let value):
            guard let int16 = Int16(exactly: value) else { throw CBORDecoderError("value \(value) overflows Int16") }
            return int16
        default:
            throw CBORDecoderError("member \(schema.id) expected .int or .uint but got \(next) instead")
        }
    }

    public func readInteger(_ schema: Schema) throws -> Int32 {
        guard decoder.hasNext() else {
            throw CBORDecoderError("member \(schema.id) ended unexpectedly")
        }
        try nullCheck()
        let next = try decoder.popNext()
        switch next {
        case .int(let value):
            guard let int32 = Int32(exactly: value) else { throw CBORDecoderError("value \(value) overflows Int32") }
            return int32
        case .uint(let value):
            guard let int32 = Int32(exactly: value) else { throw CBORDecoderError("value \(value) overflows Int32") }
            return int32
        default:
            throw CBORDecoderError("member \(schema.id) expected .int or .uint but got \(next) instead")
        }
    }

    public func readLong(_ schema: Schema) throws -> Int64 {
        guard decoder.hasNext() else {
            throw CBORDecoderError("member \(schema.id) ended unexpectedly")
        }
        try nullCheck()
        let next = try decoder.popNext()
        switch next {
        case .int(let value):
            return value
        case .uint(let value):
            guard let int64 = Int64(exactly: value) else { throw CBORDecoderError("value \(value) overflows Int64") }
            return int64
        default:
            throw CBORDecoderError("member \(schema.id) expected .int or .uint but got \(next) instead")
        }
    }

    public func readFloat(_ schema: Schema) throws -> Float {
        guard decoder.hasNext() else {
            throw CBORDecoderError("member \(schema.id) ended unexpectedly")
        }
        try nullCheck()
        let next = try decoder.popNext()
        switch next {
        case .double(let value):
            return Float(value)
        case .int(let value):
            return Float(value)
        case .uint(let value):
            return Float(value)
        default:
            throw CBORDecoderError("member \(schema.id) expected .double, .int, or .uint but got .\(next) instead")
        }
    }

    public func readDouble(_ schema: Schema) throws -> Double {
        guard decoder.hasNext() else {
            throw CBORDecoderError("member \(schema.id) ended unexpectedly")
        }
        try nullCheck()
        let next = try decoder.popNext()
        switch next {
        case .double(let value):
            return value
        case .int(let value):
            return Double(value)
        case .uint(let value):
            return Double(value)
        default:
            throw CBORDecoderError("member \(schema.id) expected .double, .int, or .uint but got .\(next) instead")
        }
    }

    public func readBigInteger(_ schema: Schema) throws -> BigInteger {
        guard decoder.hasNext() else {
            throw CBORDecoderError("member \(schema.id) ended unexpectedly")
        }
        try nullCheck()
        // Accepts an int, a uint, or a bignum (tag 2 or 3).  The decoder is left unmoved on failure.
        do {
            return try BigInteger(crt: try decoder.popNextBigInteger())
        } catch {
            throw CBORDecoderError("member \(schema.id) expected an integer or bignum: \(error)")
        }
    }

    public func readBigDecimal(_ schema: Schema) throws -> BigDecimal {
        guard decoder.hasNext() else {
            throw CBORDecoderError("member \(schema.id) ended unexpectedly")
        }
        try nullCheck()
        // A decimal fraction (tag 4) is the expected encoding.  An integer of any size, or a float, is accepted too.
        // Integers are read as big integers because `popNext()` can't read a negative integer below `Int64.min`.
        // Each of these pops leaves the decoder unmoved when the next item isn't of its kind.
        do {
            if let value = try? decoder.popNextBigDecimal() {
                return try BigDecimal(crt: value)
            }
            if let value = try? decoder.popNextBigInteger() {
                return try BigDecimal(value.toString())
            }
        } catch {
            throw CBORDecoderError("member \(schema.id) could not be read as a decimal: \(error)")
        }
        // `popNext()` reads anything else, and throws the error for a malformed decimal fraction or bignum.
        let next: CBORType
        do {
            next = try decoder.popNext()
        } catch {
            throw CBORDecoderError("member \(schema.id) could not be read as a decimal: \(error)")
        }
        guard case .double(let value) = next else {
            throw CBORDecoderError("member \(schema.id) expected a decimal fraction or number but got \(next) instead")
        }
        do {
            return try BigDecimal("\(value)")
        } catch {
            throw CBORDecoderError("member \(schema.id) could not be read as a decimal: \(error)")
        }
    }

    public func readString(_ schema: Schema) throws -> String {
        guard decoder.hasNext() else {
            throw CBORDecoderError("member \(schema.id) ended unexpectedly")
        }
        try nullCheck()
        let next = try decoder.popNext()
        guard case .text(let value) = next else {
            throw CBORDecoderError("member \(schema.id) expected .text but got \(next) instead")
        }
        return value
    }

    public func readDocument(_ schema: Schema) throws -> any SmithyDocument {
        throw SerializerError("Document type not implemented in CBOR")
    }

    public func readTimestamp(_ schema: Schema) throws -> Date {
        guard decoder.hasNext() else {
            throw CBORDecoderError("member \(schema.id) ended unexpectedly")
        }
        try nullCheck()
        let next = try decoder.popNext()
        guard case .date(let value) = next else {
            throw CBORDecoderError("member \(schema.id) expected .date but got \(next) instead")
        }
        return value
    }

    public func readStruct<T: DeserializableStruct>(_ schema: Schema, _ value: inout T) throws {
        guard depth < maxDepth else { throw CBORDecoderError("Maximum recursive depth exceeded during readStruct()") }
        depth += 1
        defer { depth -= 1 }
        let structureSchema: Schema
        switch schema.type {
        case .structure, .union:
            structureSchema = schema
        case .member:
            guard let target = schema.target else { throw CBORDecoderError("Expected non-nil target on \(schema)") }
            structureSchema = target
        default:
            throw CBORDecoderError("unexpected schema type \(schema.type) used with readStruct")
        }

        guard decoder.hasNext() else {
            throw CBORDecoderError("struct \(schema.id) ended unexpectedly")
        }
        try nullCheck()
        let start = try decoder.popNext()
        switch start {
        case .indef_map_start:
            guard decoder.hasNext() else {
                throw CBORDecoderError("struct \(schema.id) ended unexpectedly")
            }
            var next = try decoder.popNext()
            while next != .indef_break {
                guard case .text(let memberName) = next else {
                    throw CBORDecoderError("struct \(schema.id) expected text, received \(next)")
                }
                do {
                    if let member = structureSchema.members.first(where: { $0.id.member == memberName }) {
                        try value.deserializeMember(member, self)
                    } else {
                        try skipValue()
                    }
                } catch is DecodedNull {
                    // skip null
                }
                guard decoder.hasNext() else {
                    throw CBORDecoderError("struct \(schema.id) ended unexpectedly")
                }
                next = try decoder.popNext()
            }
        case .map_start(let count):
            for _ in 0..<count {
                guard decoder.hasNext() else {
                    throw CBORDecoderError("Struct \(schema.id) ended unexpectedly")
                }
                let next = try decoder.popNext()
                guard case .text(let memberName) = next else {
                    throw CBORDecoderError("expected CBOR text \(schema.id) ended unexpectedly")
                }

                do {
                    if let member = structureSchema.members.first(where: { $0.id.member == memberName }) {
                        try value.deserializeMember(member, self)
                    } else {
                        try skipValue()
                    }
                } catch is DecodedNull {
                    // skip null
                }
            }
        default:
            throw CBORDecoderError("Struct \(schema.id) did not start with .map_start or .indef_map_start")
        }
    }

    private func skipValue() throws {
        guard depth < maxDepth else { throw CBORDecoderError("Maximum recursive depth exceeded during skipValue()") }
        depth += 1
        defer { depth -= 1 }
        let next = try decoder.popNext()
        switch next {
        case .array_start(let count):
            for _ in 0..<count {
                try skipValue()
            }
        case .indef_array_start:
            while try !decoder.isIndefBreak() {
                try skipValue()
            }
            _ = try decoder.popNext()
        case .map_start(let count):
            for _ in 0..<count {
                try skipValue() // skip key
                try skipValue() // skip value
            }
        case .indef_map_start:
            while try !decoder.isIndefBreak() {
                try skipValue() // skip key
                try skipValue() // skip value
            }
            _ = try decoder.popNext()
        case .array, .bigDecimal, .bigInteger, .bool, .bytes, .date, .double, .int, .map, .null, .tag, .text, .uint,
             .undefined:
            break
        case .indef_break, .indef_bytes_start, .indef_text_start:
            throw CBORDecoderError("unexpected \(next)")
        default:
            // Self-contained values added by newer CRT versions (e.g. bignums) have no children to skip.
            break
        }
    }

    public func readList<E>(_ schema: Schema, _ consumer: ReadValueConsumer<E>) throws -> [E] {
        guard depth < maxDepth else { throw CBORDecoderError("Maximum recursive depth exceeded during readList()") }
        depth += 1
        defer { depth -= 1 }
        guard decoder.hasNext() else {
            throw CBORDecoderError("List \(schema.id) ended unexpectedly")
        }
        try nullCheck()
        var list = [E]()
        let start = try decoder.popNext()
        switch start {
        case .indef_array_start:
            guard decoder.hasNext() else {
                throw CBORDecoderError("List \(schema.id) ended unexpectedly")
            }
            while try !decoder.isIndefBreak() {
                do {
                    let nextElement = try consumer(self)
                    list.append(nextElement)
                } catch is DecodedNull {
                    // skip the null
                }
                guard decoder.hasNext() else {
                    throw CBORDecoderError("struct \(schema.id) ended unexpectedly")
                }
            }
            // pop the indef_break
            _ = try decoder.popNext()
        case .array_start(let count):
            for _ in 0..<count {
                do {
                    let nextElement = try consumer(self)
                    list.append(nextElement)
                } catch is DecodedNull {
                    // skip the null
                }
            }
        default:
            throw CBORDecoderError("List \(schema.id) did not start with .array_start or .indef_array_start")
        }
        return list
    }

    public func readMap<V>( _ schema: Schema, _ consumer: ReadValueConsumer<V>) throws -> [String: V] {
        guard depth < maxDepth else { throw CBORDecoderError("Maximum recursive depth exceeded during readMap()") }
        depth += 1
        defer { depth -= 1 }
        guard decoder.hasNext() else {
            throw CBORDecoderError("Map \(schema.id) ended unexpectedly")
        }
        try nullCheck()
        var map = [String: V]()
        let start = try decoder.popNext()
        switch start {
        case .indef_map_start:
            guard decoder.hasNext() else {
                throw CBORDecoderError("Map \(schema.id) ended unexpectedly")
            }
            var next = try decoder.popNext()
            while next != .indef_break {
                guard case .text(let key) = next else {
                    throw CBORDecoderError("map \(schema.id) expected text, received \(next)")
                }
                do {
                    let value = try consumer(self)
                    map[key] = value
                } catch is DecodedNull {
                    // skip the null
                }
                guard decoder.hasNext() else {
                    throw CBORDecoderError("map \(schema.id) ended unexpectedly")
                }
                next = try decoder.popNext()
            }
        case .map_start(let count):
            for _ in 0..<count {
                let next = try decoder.popNext()
                guard case .text(let key) = next else {
                    throw CBORDecoderError("map \(schema.id) expected text, received \(next)")
                }
                do {
                    let value = try consumer(self)
                    map[key] = value
                } catch is DecodedNull {
                    // skip the null
                }
            }
        default:
            throw CBORDecoderError("Map \(schema.id) did not start with .map_start or .indef_map_start")
        }
        return map
    }

    /// Container size is not implemented & returns unknown size, even for definite CBOR maps & arrays
    public var containerSize: Int = -1

    public var mediaType: String? { "application/cbor" }

    private func nullCheck() throws {
        if try decoder.isNull() {
            _ = try decoder.popNext()
            throw DecodedNull()
        }
    }
}
