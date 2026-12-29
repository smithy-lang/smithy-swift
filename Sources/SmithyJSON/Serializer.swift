//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import struct Foundation.Data
import struct Foundation.Date
import struct Smithy.BigDecimal
import struct Smithy.BigInteger
@_spi(SchemaBasedSerde)
import enum Smithy.Prelude
@_spi(SchemaBasedSerde)
import class Smithy.Schema
import enum Smithy.ShapeType
@_spi(SchemaBasedSerde)
import class Smithy.TimestampFormatTrait
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.SerializableStruct
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.ShapeSerializer
@_spi(SmithyTimestamps) import struct SmithyTimestamps.TimestampFormatter

@_spi(SchemaBasedSerde)
public final class Serializer: ShapeSerializer {
    // ASCII (and UTF-8) values for significant characters in JSON
    private static let backspace: UInt8 = 8
    private static let tab: UInt8 = 9
    private static let lineFeed: UInt8 = 10
    private static let formFeed: UInt8 = 12
    private static let cr: UInt8 = 13
    private static let doubleQuote: UInt8 = 34
    static let comma: UInt8 = 44
    private static let minus: UInt8 = 45
    private static let zero: UInt8 = 48
    private static let colon: UInt8 = 58
    private static let openingSquareBrace: UInt8 = 91
    private static let backslash: UInt8 = 92
    private static let closingSquareBrace: UInt8 = 93
    private static let b: UInt8 = 98
    private static let f: UInt8 = 102
    private static let n: UInt8 = 110
    private static let r: UInt8 = 114
    private static let t: UInt8 = 116
    private static let u: UInt8 = 117
    private static let openingCurlyBrace: UInt8 = 123
    private static let closingCurlyBrace: UInt8 = 125

    // ASCII (and UTF-8) sequences for multicharacter tokens used in JSON
    private static let trueBytes = "true".utf8
    private static let falseBytes = "false".utf8
    private static let nullBytes = "null".utf8
    private static let nan = "\"NaN\"".utf8
    private static let positiveInfinity = "\"Infinity\"".utf8
    private static let negativeInfinity = "\"-Infinity\"".utf8
    private static let wholeNumberSuffix = ".0".utf8

    let usesJSONNameTrait: Bool

    // Swift checks at runtime for overlapping access to a class's stored properties.  These properties
    // are accessed several times for each value written, so the checks take a large part of the time
    // needed to serialize.  They are safe to turn off because an instance is only used from one thread
    // at a time, and no code outside this type runs while either property is being modified.
    @exclusivity(unchecked) private var _data: [UInt8]
    @exclusivity(unchecked) private var _needsComma = false

    /// The keys for the structure or union whose members are being written.
    private var _currentKeys: StructureKeysExtension?

    /// The schema last passed to `writeStruct`, and its keys.
    ///
    /// Elements of a list or map all have the same schema, so this saves getting the keys from the
    /// schema for each element.
    private var _lastStructure: (schema: Schema, keys: StructureKeysExtension)?

    public init(usesJSONNameTrait: Bool) {
        self.usesJSONNameTrait = usesJSONNameTrait
        // Most requests are small, and event streams create a serializer for every event, so start with
        // a small buffer.  The array grows geometrically when more space is needed.
        self._data = [UInt8]()
        self._data.reserveCapacity(1024)
    }

    public func writeStruct<S>(_ schema: Schema, _ value: S) throws where S: SerializableStruct {
        try writeCommaAndStructureKeyIfNeeded(schema)

        // Save the comma state while writing the structure, and open the structure with '{'
        let savedNeedsComma = self._needsComma
        self._needsComma = false
        _data.append(Self.openingCurlyBrace)

        // Write the members of the structure, saving the keys of any structure that contains this one
        let savedKeys = self._currentKeys
        self._currentKeys = try structureKeys(for: schema)
        try value.serializeMembers(schema, self)
        self._currentKeys = savedKeys

        // Close the structure with '}', and restore the comma state
        _data.append(Self.closingCurlyBrace)
        self._needsComma = savedNeedsComma
    }

    public func writeList<E>(
        _ schema: Schema,
        _ value: [E],
        _ consumer: (E, any ShapeSerializer) throws -> Void
    ) throws {
        try writeCommaAndStructureKeyIfNeeded(schema)

        // Save the comma state while writing the list, and open the list with '['
        let savedNeedsComma = self._needsComma
        self._needsComma = false
        _data.append(Self.openingSquareBrace)

        // Write the members of the list.  This method is called through a protocol so it is not specialized
        // for the element type, and reading from a buffer is much faster than using an iterator.
        let serializer: any ShapeSerializer = self
        try value.withUnsafeBufferPointer { elements in
            for index in elements.indices {
                try consumer(elements[index], serializer)
            }
        }

        // Close the list with ']', and restore the comma state
        _data.append(Self.closingSquareBrace)
        self._needsComma = savedNeedsComma
    }

    public func writeMap<V>(
        _ schema: Schema,
        _ value: [String: V],
        _ consumer: (V, any ShapeSerializer) throws -> Void
    ) throws {
        try writeCommaAndStructureKeyIfNeeded(schema)

        // Save the comma state while writing the map, and open the map with '{'
        let savedNeedsComma = self._needsComma
        self._needsComma = false
        _data.append(Self.openingCurlyBrace)

        // Write the keys and members of the map.  This method is called through a protocol so it is not
        // specialized for the value type, and using indices is faster than using an iterator.
        let serializer: any ShapeSerializer = self
        let keys = value.keys
        let values = value.values
        var index = value.startIndex
        var isFirst = true
        while index != value.endIndex {
            // Write the comma (if needed), map key and a colon
            if !isFirst { _data.append(Self.comma) }
            isFirst = false
            append(string: keys[index])
            _data.append(Self.colon)

            // Write the map value without a leading comma
            self._needsComma = false
            try consumer(values[index], serializer)
            value.formIndex(after: &index)
        }

        // Close the map with '}', and restore the comma state
        _data.append(Self.closingCurlyBrace)
        self._needsComma = savedNeedsComma
    }

    public func writeBoolean(_ schema: Schema, _ value: Bool) throws {
        try writeCommaAndStructureKeyIfNeeded(schema)
        _data.append(contentsOf: value ? Self.trueBytes : Self.falseBytes)
    }

    public func writeByte(_ schema: Schema, _ value: Int8) throws {
        try writeCommaAndStructureKeyIfNeeded(schema)
        append(magnitude: UInt64(value.magnitude), isNegative: value < 0)
    }

    public func writeShort(_ schema: Schema, _ value: Int16) throws {
        try writeCommaAndStructureKeyIfNeeded(schema)
        append(magnitude: UInt64(value.magnitude), isNegative: value < 0)
    }

    public func writeInteger(_ schema: Schema, _ value: Int32) throws {
        try writeCommaAndStructureKeyIfNeeded(schema)
        append(magnitude: UInt64(value.magnitude), isNegative: value < 0)
    }

    public func writeLong(_ schema: Schema, _ value: Int64) throws {
        try writeCommaAndStructureKeyIfNeeded(schema)
        append(magnitude: UInt64(value.magnitude), isNegative: value < 0)
    }

    public func writeFloat(_ schema: Schema, _ value: Float) throws {
        try writeFloatingPoint(schema, value)
    }

    public func writeDouble(_ schema: Schema, _ value: Double) throws {
        try writeFloatingPoint(schema, value)
    }

    public func writeBigInteger(_ schema: Schema, _ value: BigInteger) throws {
        try writeCommaAndStructureKeyIfNeeded(schema)
        _data.append(contentsOf: try value.toString().utf8)
    }

    public func writeBigDecimal(_ schema: Schema, _ value: BigDecimal) throws {
        try writeCommaAndStructureKeyIfNeeded(schema)
        _data.append(contentsOf: try value.toString().utf8)
    }

    public func writeString(_ schema: Schema, _ value: String) throws {
        try writeCommaAndStructureKeyIfNeeded(schema)
        append(string: value)
    }

    public func writeBlob(_ schema: Schema, _ value: Data) throws {
        try writeCommaAndStructureKeyIfNeeded(schema)

        // Blob is written as a string surrounded by double quotes.
        // Foundation's base64EncodedData() returns UTF-8 bytes for the data in base64.
        // None of the characters used in Base64 require escaping, so the UTF-8 may be
        // copied directly into JSON.
        _data.append(Self.doubleQuote)
        _data.append(contentsOf: value.base64EncodedData())
        _data.append(Self.doubleQuote)
    }

    public func writeTimestamp(_ schema: Schema, _ value: Date) throws {
        // Get the timestamp format
        let timestampFormat = schema.traits.getTrait(TimestampFormatTrait.self)?.format ?? .epochSeconds

        // Depending on format, timestamp is written either as a string or double.
        switch timestampFormat {
        case .dateTime, .httpDate:
            let dateTimeString = TimestampFormatter(format: timestampFormat).string(from: value)
            try writeString(schema, dateTimeString)
        case .epochSeconds:
            // Adding zero changes negative zero to zero, and has no effect on any other value
            try writeDouble(schema, value.timeIntervalSince1970 + 0.0)
        }
    }

    public func writeNull(_ schema: Schema) throws {
        try writeCommaAndStructureKeyIfNeeded(schema)
        _data.append(contentsOf: Self.nullBytes)
    }

    public var data: Data? {
        get throws {
            // Return the encoded data, substituting `nil` if empty
            !_data.isEmpty ? Data(_data) : nil
        }
    }

    public var mediaType: String? { !_data.isEmpty ? "application/json" : nil }

    // MARK: - Private methods

    // An implementation of Smithy's floating point encoding, usable for any Swift floating point type.
    private func writeFloatingPoint<FP: BinaryFloatingPoint & CustomStringConvertible>(
        _ schema: Schema,
        _ value: FP
    ) throws {
        try writeCommaAndStructureKeyIfNeeded(schema)

        // Write the appropriate string for .nan, .infinity, and -.infinity values
        // else just write the number
        guard !value.isNaN else {
            _data.append(contentsOf: Self.nan)
            return
        }
        guard value.isFinite else {
            _data.append(contentsOf: value < 0 ? Self.negativeInfinity : Self.positiveInfinity)
            return
        }

        // Whole numbers are common (timestamps, for example) and are much faster to write as an integer.
        // Below this limit, `description` always writes a whole number as its digits followed by ".0".
        let wholeNumberLimit = FP(sign: .plus, exponent: FP.Exponent(FP.significandBitCount), significand: 1)
        if value.magnitude < wholeNumberLimit && value == value.rounded(.towardZero) {
            append(magnitude: UInt64(value.magnitude), isNegative: value.sign == .minus)
            _data.append(contentsOf: Self.wholeNumberSuffix)
        } else {
            _data.append(contentsOf: value.description.utf8)
        }
    }

    /// Appends an integer in base 10.
    private func append(magnitude: UInt64, isNegative: Bool) {
        // The longest value is 20 bytes: UInt64.max has 20 digits, Int64.min has 19 digits and a sign.
        let maxLength = 20
        withUnsafeTemporaryAllocation(of: UInt8.self, capacity: maxLength) { buffer in
            // Digits are produced from last to first, so fill the buffer from the end
            var start = maxLength
            var remaining = magnitude
            repeat {
                let (quotient, digit) = remaining.quotientAndRemainder(dividingBy: 10)
                start -= 1
                buffer[start] = Self.zero + UInt8(digit)
                remaining = quotient
            } while remaining != 0
            if isNegative {
                start -= 1
                buffer[start] = Self.minus
            }
            _data.append(contentsOf: UnsafeBufferPointer(rebasing: buffer[start..<maxLength]))
        }
    }

    /// Appends a string, surrounded by double quotes.
    ///
    /// Escapes the characters that the JSON spec requires us to escape.  We don't escape forward-slash
    /// because we never embed JSON in XML or use it in URLs.
    ///
    /// The string is handled as UTF-8 bytes rather than Characters: a grapheme cluster such as "\r\n" is a
    /// single Character whose asciiValue collapses to one byte, which would silently drop the carriage
    /// return.  UTF-8 lead & continuation bytes (>= 0x80) never require escaping.
    private func append(string: String) {
        _data.append(Self.doubleQuote)
        var string = string
        string.withUTF8 { utf8 in
            // Alternate between copying a run of bytes that don't need escaping, and escaping a single byte
            var runStart = 0
            while true {
                let runEnd = Self.indexOfByteToEscape(in: utf8, from: runStart)
                if runEnd > runStart {
                    _data.append(contentsOf: UnsafeBufferPointer(rebasing: utf8[runStart..<runEnd]))
                }
                guard runEnd < utf8.count else { break }
                append(escaped: utf8[runEnd])
                runStart = runEnd + 1
            }
        }
        _data.append(Self.doubleQuote)
    }

    /// Finds the next byte that must be escaped: a control character, double quote, or backslash.
    /// - Returns: The index of the byte, or `utf8.count` if there are no more bytes to escape.
    private static func indexOfByteToEscape(in utf8: UnsafeBufferPointer<UInt8>, from start: Int) -> Int {
        var index = start
        let bytes = UnsafeRawBufferPointer(utf8)

        // Test eight bytes at a time.  Each expression below sets the high bit of a byte that matches.  A
        // match can cause a false match in a later (more significant) byte but never in an earlier one,
        // so the lowest bit that is set always belongs to the first match.
        let ones: UInt64 = 0x0101_0101_0101_0101
        let highBits: UInt64 = 0x8080_8080_8080_8080
        while index + 8 <= bytes.count {
            let word = UInt64(littleEndian: bytes.loadUnaligned(fromByteOffset: index, as: UInt64.self))
            let quotes = word ^ (ones &* UInt64(doubleQuote)) // bytes that match become zero
            let backslashes = word ^ (ones &* UInt64(backslash))
            let controlMatches = (word &- ones &* 0x20) & ~word
            let quoteMatches = (quotes &- ones) & ~quotes
            let backslashMatches = (backslashes &- ones) & ~backslashes
            let matches = (controlMatches | quoteMatches | backslashMatches) & highBits
            if matches != 0 { return index + matches.trailingZeroBitCount / 8 }
            index += 8
        }

        // Test the remaining bytes one at a time
        while index < bytes.count {
            let byte = bytes[index]
            if byte < 0x20 || byte == doubleQuote || byte == backslash { return index }
            index += 1
        }
        return index
    }

    /// Appends the escape sequence for a control character, double quote, or backslash.
    private func append(escaped byte: UInt8) {
        _data.append(Self.backslash)
        switch byte {
        case Self.doubleQuote, Self.backslash:
            _data.append(byte)
        case Self.backspace:
            _data.append(Self.b)
        case Self.formFeed:
            _data.append(Self.f)
        case Self.lineFeed:
            _data.append(Self.n)
        case Self.cr:
            _data.append(Self.r)
        case Self.tab:
            _data.append(Self.t)
        default:
            // Any C0 control without a short form must be \u00XX-escaped (RFC 8259)
            _data.append(Self.u)
            _data.append(Self.zero)
            _data.append(Self.zero)
            _data.append(Self.digits[Int(byte >> 4)])
            _data.append(Self.digits[Int(byte & 0x0F)])
        }
    }

    /// Gets the keys for the members of a structure or union.
    /// - Parameter schema: The schema for the structure or union, or for a member that targets it.
    private func structureKeys(for schema: Schema) throws -> StructureKeysExtension {
        if let _lastStructure, _lastStructure.schema === schema { return _lastStructure.keys }
        // Store keys on the target, so they are shared by every member that targets this structure
        let keys = try (schema.target ?? schema).getOrCreateExtension(StructureKeysExtension.self)
        _lastStructure = (schema, keys)
        return keys
    }

    @inline(__always)
    private func writeCommaAndStructureKeyIfNeeded(_ schema: Schema) throws {
        // Write a comma if following another element of a structure, union, or collection.
        // needsComma is set to true after writing a comma, since all elements other than
        // the first will need a comma.
        let needsComma = self._needsComma
        self._needsComma = true

        // If this is a member of a structure or union, write the key, which includes a
        // double-quoted JSON string plus a colon.
        guard schema.containerType == .structure || schema.containerType == .union else {
            if needsComma { _data.append(Self.comma) }
            return
        }

        // Use the stored key if this is a member of the structure being written.  It starts with a comma.
        let index = schema.index
        if let members = _currentKeys?.members, members.indices.contains(index),
           members[index].schemaID == ObjectIdentifier(schema) {
            let key = usesJSONNameTrait ? members[index].jsonName : members[index].memberName
            key.withUnsafeBufferPointer { bytes in
                _data.append(contentsOf: needsComma ? bytes : UnsafeBufferPointer(rebasing: bytes.dropFirst()))
            }
            return
        }

        // Otherwise the member is being written on its own, so get the key from its own schema.
        if needsComma { _data.append(Self.comma) }
        let name = if usesJSONNameTrait {
            try schema.getOrCreateExtension(JSONNameExtension.self).name
        } else {
            try schema.getOrCreateExtension(MemberNameExtension.self).name
        }
        guard let name else { return }
        _data.append(contentsOf: name)
    }

    static let digits: [UInt8] = "0123456789abcdef".compactMap { $0.asciiValue }

    /// Encodes the passed name as the UTF-8 bytes for a JSON object key.
    ///
    /// The returned bytes include the enclosing double-quotes and a trailing colon, and any
    /// characters requiring escaping in JSON have been escaped.  Used by the schema extensions
    /// that cache a member's serialized key; see ``MemberNameExtension`` & ``JSONNameExtension``.
    /// - Parameter name: The key name to be encoded.
    /// - Returns: The UTF-8 bytes for the JSON representation of the key.
    static func writeKey(name: String) throws -> [UInt8] {
        // Create a Serializer & use it to write the key to a JSON string,
        // surrounded by double quotes.
        let serializer = Serializer(usesJSONNameTrait: false)
        try serializer.writeString(Smithy.Prelude.stringSchema, name)

        // Append a colon to the end, then copy the bytes to a new array that is only as large as needed.
        // The copy is made from a buffer pointer because creating an array from another array doesn't
        // copy; the key would share, and keep alive, the serializer's much larger buffer.
        serializer._data.append(Self.colon)
        return serializer._data.withUnsafeBufferPointer { [UInt8]($0) }
    }
}
