//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import struct Foundation.Data
import struct Foundation.Date
import func Foundation.memcmp
@_spi(SchemaBasedSerde)
@_spi(SmithyDocumentImpl) import Smithy
@_spi(SchemaBasedSerde)
import struct SmithySerialization.DecodedNull
@_spi(SchemaBasedSerde)
import class SmithySerialization.DefaultValueDeserializer
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.DeserializableStruct
import struct SmithySerialization.SerializerError
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.ShapeDeserializer
@_spi(SmithyTimestamps) import struct SmithyTimestamps.TimestampFormatter

/// A shape deserializer that reads UTF-8 JSON bytes directly into modeled types.
///
/// The JSON is parsed in a single pass as it is read into the model; no intermediate representation
/// of the JSON document is created.  The deserializer keeps a position in the JSON bytes, and each `read`
/// call consumes the JSON value at the current position.  When a structure, union, list, or map is read,
/// the deserializer passes itself to the consumer for each member or element, positioned at that member's
/// or element's value.
///
/// Values that are not read into the model (i.e. object keys with no matching member) are skipped, but are
/// still validated, so a JSON document that is not valid causes deserialization to fail.
@_spi(SchemaBasedSerde)
public final class Deserializer: ShapeDeserializer {

    /// The maximum nesting depth of JSON objects & arrays.  Prevents stack overflow on malicious input.
    ///
    /// This is the same limit that Foundation's `JSONSerialization` imposes.
    static let maxDepth = 512

    let usesJSONNameTrait: Bool

    /// The JSON bytes, followed by a zero byte.
    ///
    /// The zero byte is a sentinel which terminates every scan, since it cannot appear in valid JSON.
    /// This allows bytes to be read without checking the position against the end of the buffer.
    private let bytes: UnsafeMutablePointer<UInt8>

    /// The number of JSON bytes in `bytes`, not including the sentinel.
    private let count: Int

    /// The position at which the JSON value begins.  Nonzero only when the JSON begins with a byte order mark.
    private let startPosition: Int

    /// The position of the next byte to be read.
    private var position: Int

    /// The number of JSON objects & arrays enclosing the current position.
    private var depth = 0

    /// The schema of the last structure or union that was read, and its members.
    private var lastStructure: (schema: Schema, members: StructureMembersExtension)?

    public init(usesJSONNameTrait: Bool, data: Data) throws {
        self.usesJSONNameTrait = usesJSONNameTrait
        if data.isEmpty {
            // An empty body is read as an empty JSON object.
            self.count = 2
            self.bytes = .allocate(capacity: 3)
            self.bytes[0] = .openingCurlyBrace
            self.bytes[1] = .closingCurlyBrace
            self.bytes[2] = 0
        } else {
            self.count = data.count
            self.bytes = .allocate(capacity: data.count + 1)
            data.copyBytes(to: bytes, count: data.count)
            self.bytes[data.count] = 0
        }
        // Skip a UTF-8 byte order mark, if present.
        let hasBOM = count >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF
        self.startPosition = hasBOM ? 3 : 0
        self.position = startPosition
    }

    deinit {
        bytes.deallocate()
    }

    // MARK: - ShapeDeserializer

    public func readStruct<T>(_ schema: Schema, _ value: inout T) throws where T: DeserializableStruct {
        try read { try readStructValue(schema, &value) }
    }

    public func readList<E>(_ schema: Schema, _ consumer: (any ShapeDeserializer) throws -> E) throws -> [E] {
        try read { try readListValue(consumer) }
    }

    public func readMap<V>(_ schema: Schema, _ consumer: (any ShapeDeserializer) throws -> V) throws -> [String: V] {
        try read { try readMapValue(consumer) }
    }

    public func readBoolean(_ schema: Schema) throws -> Bool {
        try read {
            try nullCheck()
            switch bytes[position] {
            case .t:
                try consumeLiteral("true")
                return true
            case .f:
                try consumeLiteral("false")
                return false
            default:
                throw SerializerError("Expected bool")
            }
        }
    }

    public func readBlob(_ schema: Schema) throws -> Data {
        try read {
            try nullCheck()
            guard bytes[position] == .doubleQuote else { throw SerializerError("Expected string") }
            let data = try withStringBytes { string -> Data? in
                // The bytes are only used during decoding, so they don't need to be copied.
                guard let start = string.baseAddress, !string.isEmpty else { return Data() }
                let base64 = Data(
                    bytesNoCopy: UnsafeMutableRawPointer(mutating: start), count: string.count, deallocator: .none
                )
                return Data(base64Encoded: base64)
            }
            guard let data else { throw SerializerError("String is not valid base64") }
            return data
        }
    }

    public func readByte(_ schema: Schema) throws -> Int8 {
        try read { try readIntegerValue(Int8.self, name: "Int8") }
    }

    public func readShort(_ schema: Schema) throws -> Int16 {
        try read { try readIntegerValue(Int16.self, name: "Int16") }
    }

    public func readInteger(_ schema: Schema) throws -> Int32 {
        try read { try readIntegerValue(Int32.self, name: "Int32") }
    }

    public func readLong(_ schema: Schema) throws -> Int64 {
        try read { try readIntegerValue(Int64.self, name: "Int64") }
    }

    public func readFloat(_ schema: Schema) throws -> Float {
        try read { Float(try readFloatingPoint()) }
    }

    public func readDouble(_ schema: Schema) throws -> Double {
        try read { try readFloatingPoint() }
    }

    // JSON-based protocols write bigInteger & bigDecimal as JSON numbers.  The number is read from its text as
    // written, so no digits are lost.

    public func readBigInteger(_ schema: Schema) throws -> BigInteger {
        try read {
            try nullCheck()
            guard let number = try scanNumber() else { throw SerializerError("Expected number") }
            let text = numberText(number)
            if number.isInteger, let bigInteger = try? BigInteger(text) { return bigInteger }

            // A number written with a fraction or exponent, e.g. "5.0" or "1.5e20", is read if it's a whole number.
            guard let wholeNumber = (try? BigDecimal(text))?.wholeNumberText(),
                  let bigInteger = try? BigInteger(wholeNumber) else {
                throw SerializerError("Number \(text) is not a whole number that fits a BigInteger")
            }
            return bigInteger
        }
    }

    public func readBigDecimal(_ schema: Schema) throws -> BigDecimal {
        try read {
            try nullCheck()
            guard let number = try scanNumber() else { throw SerializerError("Expected number") }
            return try bigDecimalValue(number)
        }
    }

    public func readString(_ schema: Schema) throws -> String {
        try read {
            try nullCheck()
            guard bytes[position] == .doubleQuote else { throw SerializerError("Expected string") }
            return try readStringValue()
        }
    }

    public func readDocument(_ schema: Schema) throws -> any SmithyDocument {
        try read { try readDocumentValue() }
    }

    public func readTimestamp(_ schema: Schema) throws -> Date {
        try read {
            try nullCheck()
            let timestampFormat = schema.getTrait(TimestampFormatTrait.self)?.format ?? .epochSeconds
            switch timestampFormat {
            case .dateTime, .httpDate:
                guard bytes[position] == .doubleQuote else {
                    throw SerializerError("Expected string for timestamp format \(timestampFormat)")
                }
                let string = try readStringValue()
                guard let date = TimestampFormatter(format: timestampFormat).date(from: string) else {
                    throw SerializerError("Timestamp string \"\(string)\" is invalid for type \(timestampFormat)")
                }
                return date
            case .epochSeconds:
                guard let number = try scanNumber() else {
                    throw SerializerError("Expected number for epochSeconds timestamp")
                }
                return Date(timeIntervalSince1970: doubleValue(number))
            }
        }
    }

    /// The number of members or elements in the JSON object or array at the current position.
    ///
    /// Returns `-1` if the value at the current position is not an object or array, or is not valid JSON.
    /// Reading this property does not change the position of the deserializer.
    public var containerSize: Int {
        let savedPosition = position
        let savedDepth = depth
        defer {
            position = savedPosition
            depth = savedDepth
        }
        if depth == 0 { position = startPosition }
        return (try? countContainerElements()) ?? -1
    }

    public var mediaType: String? { "application/json" }

    // MARK: - Reading values

    /// Wraps every public read operation.
    ///
    /// When called on the top-level value (i.e. not from within a structure or collection), the read starts at the
    /// beginning of the JSON, and after the read, verifies that no data other than whitespace follows the value.
    @inline(__always)
    private func read<R>(_ body: () throws -> R) throws -> R {
        guard depth == 0 else { return try body() }
        position = startPosition
        let result = try body()
        skipWhitespace()
        guard position == count else { throw syntaxError("unexpected data after JSON value") }
        return result
    }

    private func readStructValue<T: DeserializableStruct>(_ schema: Schema, _ value: inout T) throws {
        try nullCheck()
        guard bytes[position] == .openingCurlyBrace else { throw SerializerError("Expected object") }
        position += 1
        try enterContainer()
        defer { depth -= 1 }

        let membersExtension = try membersExtension(for: schema)
        let members = membersExtension.members
        let names = usesJSONNameTrait ? membersExtension.jsonNames : membersExtension.memberNames

        // Pre-fill members that have the required trait but no default with a zero/false/empty value.
        for member in membersExtension.requiredMembersWithoutDefault {
            try value.deserializeMember(member, Self.defaultValueDeserializer)
        }

        if peek() == .closingCurlyBrace {
            position += 1
            return
        }

        // Members are usually sent in the same order as they are modeled, so the member after the one
        // last matched is checked first.
        var expectedIndex = 0
        while true {
            guard peek() == .doubleQuote else { throw syntaxError("expected object key") }
            let memberIndex = try withStringBytes { key in
                Self.matchMember(key: key, names: names, expectedIndex: expectedIndex)
            }
            try expect(.colon, "':'")
            skipWhitespace()
            if let memberIndex {
                expectedIndex = memberIndex + 1
                if bytes[position] == .n {
                    // Skip null values in structures
                    try consumeLiteral("null")
                } else {
                    let valueStart = position
                    try value.deserializeMember(members[memberIndex], self)
                    // If the member's value was not read, skip it.
                    if position == valueStart { try skipValue() }
                }
            } else {
                // No member matches this key; skip its value
                try skipValue()
            }
            switch peek() {
            case .comma:
                position += 1
            case .closingCurlyBrace:
                position += 1
                return
            default:
                throw syntaxError("expected ',' or '}'")
            }
        }
    }

    /// Gets the members of a structure or union.
    ///
    /// The last result is kept, since the elements of a list or map all have the same schema, and getting an extension
    /// from a schema takes a lock.
    @inline(__always)
    private func membersExtension(for schema: Schema) throws -> StructureMembersExtension {
        if let lastStructure, lastStructure.schema === schema { return lastStructure.members }
        let members = try schema.getOrCreateExtension(StructureMembersExtension.self)
        lastStructure = (schema, members)
        return members
    }

    private func readListValue<E>(_ consumer: (any ShapeDeserializer) throws -> E) throws -> [E] {
        try nullCheck()
        guard bytes[position] == .openingSquareBrace else { throw SerializerError("Expected list") }
        position += 1
        try enterContainer()
        defer { depth -= 1 }

        if peek() == .closingSquareBrace {
            position += 1
            return []
        }
        var elements = ElementBuffer<E>()
        defer { elements.deallocate() }
        while true {
            skipWhitespace()
            let elementStart = position
            do {
                let element = try consumer(self)
                if position == elementStart { try skipValue() }
                elements.append(element)
            } catch is DecodedNull {
                // JSON deserializer "tolerates" nulls in non-sparse lists, so the element is left out of the list.
                // Return to the start of the element & skip it, in case it was partially read.
                position = elementStart
                try skipValue()
            }
            switch peek() {
            case .comma:
                position += 1
            case .closingSquareBrace:
                position += 1
                return elements.moveToArray()
            default:
                throw syntaxError("expected ',' or ']'")
            }
        }
    }

    private func readMapValue<V>(_ consumer: (any ShapeDeserializer) throws -> V) throws -> [String: V] {
        try nullCheck()
        guard bytes[position] == .openingCurlyBrace else { throw SerializerError("Expected map") }
        position += 1
        try enterContainer()
        defer { depth -= 1 }

        var map = [String: V]()
        if peek() == .closingCurlyBrace {
            position += 1
            return map
        }
        while true {
            guard peek() == .doubleQuote else { throw syntaxError("expected object key") }
            let key = try readStringValue()
            try expect(.colon, "':'")
            skipWhitespace()
            let valueStart = position
            do {
                map.updateValue(try consumer(self), forKey: key)
                if position == valueStart { try skipValue() }
            } catch is DecodedNull {
                // JSON deserializer "tolerates" nulls in non-sparse maps, so the key is left out of the map.
                // Return to the start of the value & skip it, in case it was partially read.
                // If the key is duplicated, the last value is used, so remove any earlier value.
                map.removeValue(forKey: key)
                position = valueStart
                try skipValue()
            }
            switch peek() {
            case .comma:
                position += 1
            case .closingCurlyBrace:
                position += 1
                return map
            default:
                throw syntaxError("expected ',' or '}'")
            }
        }
    }

    private func readDocumentValue() throws -> any SmithyDocument {
        switch peek() {
        case .openingCurlyBrace:
            return try readDocumentObject()
        case .openingSquareBrace:
            return try readDocumentArray()
        case .doubleQuote:
            return StringDocument(value: try readStringValue())
        case .t:
            try consumeLiteral("true")
            return BooleanDocument(value: true)
        case .f:
            try consumeLiteral("false")
            return BooleanDocument(value: false)
        case .n:
            try consumeLiteral("null")
            return NullDocument()
        default:
            guard let number = try scanNumber() else { throw syntaxError("expected JSON value") }
            return BigDecimalDocument(value: try bigDecimalValue(number))
        }
    }

    private func readDocumentObject() throws -> any SmithyDocument {
        position += 1 // skip '{'
        try enterContainer()
        defer { depth -= 1 }

        var object = [String: any SmithyDocument]()
        if peek() == .closingCurlyBrace {
            position += 1
            return StringMapDocument(value: object)
        }
        while true {
            guard peek() == .doubleQuote else { throw syntaxError("expected object key") }
            let key = try readStringValue()
            try expect(.colon, "':'")
            object[key] = try readDocumentValue()
            switch peek() {
            case .comma:
                position += 1
            case .closingCurlyBrace:
                position += 1
                return StringMapDocument(value: object)
            default:
                throw syntaxError("expected ',' or '}'")
            }
        }
    }

    private func readDocumentArray() throws -> any SmithyDocument {
        position += 1 // skip '['
        try enterContainer()
        defer { depth -= 1 }

        var array = [any SmithyDocument]()
        if peek() == .closingSquareBrace {
            position += 1
            return ListDocument(value: array)
        }
        while true {
            array.append(try readDocumentValue())
            switch peek() {
            case .comma:
                position += 1
            case .closingSquareBrace:
                position += 1
                return ListDocument(value: array)
            default:
                throw syntaxError("expected ',' or ']'")
            }
        }
    }

    private func readIntegerValue<I: FixedWidthInteger>(_ type: I.Type, name: String) throws -> I {
        try nullCheck()
        if let int64 = scanShortInteger() {
            guard let value = I(exactly: int64) else { throw SerializerError("Number is not \(name)") }
            return value
        }
        guard let number = try scanNumber() else { throw SerializerError("Expected number") }
        guard let int64 = int64Value(number), let value = I(exactly: int64) else {
            throw SerializerError("Number is not \(name)")
        }
        return value
    }

    private func readFloatingPoint() throws -> Double {
        try nullCheck()
        if bytes[position] == .doubleQuote {
            switch try readStringValue() {
            case "NaN":
                return .nan
            case "Infinity":
                return .infinity
            case "-Infinity":
                return -.infinity
            default:
                throw SerializerError.floatingPointError
            }
        }
        guard let number = try scanNumber() else { throw SerializerError.floatingPointError }
        return doubleValue(number)
    }

    // MARK: - Strings

    /// Reads the JSON string at the current position and returns it as a Swift `String`.
    ///
    /// The current position must be on the opening double quote of the string.
    private func readStringValue() throws -> String {
        try withUnvalidatedStringBytes { bytes, isASCII in
            // swiftlint:disable:next optional_data_string_conversion
            var string = String(decoding: bytes, as: UTF8.self)
            // Bytes that aren't valid UTF-8 are replaced while decoding, so they are valid only if none were changed.
            // This is faster than validating them separately, since decoding also validates them.
            let isValid = isASCII || string.withUTF8 { decoded in
                decoded.count == bytes.count && memcmp(decoded.baseAddress!, bytes.baseAddress!, bytes.count) == 0
            }
            guard isValid else { throw SerializerError("String is not valid UTF-8") }
            return string
        }
    }

    /// Reads the JSON string at the current position, and passes its unescaped UTF-8 bytes to `body`.
    ///
    /// The bytes passed to `body` have been validated as UTF-8, and are only valid for the duration of the call.
    /// The current position must be on the opening double quote of the string.
    /// After this method returns, the current position is just past the closing double quote.
    @inline(__always)
    private func withStringBytes<R>(_ body: (UnsafeBufferPointer<UInt8>) throws -> R) throws -> R {
        try withUnvalidatedStringBytes { bytes, isASCII in
            if !isASCII { try Self.validateUTF8(bytes) }
            return try body(bytes)
        }
    }

    /// The same as `withStringBytes(_:)`, but the bytes may not be valid UTF-8 unless they are ASCII, which is
    /// passed to `body` as well.
    @inline(__always)
    private func withUnvalidatedStringBytes<R>(
        _ body: (UnsafeBufferPointer<UInt8>, _ isASCII: Bool) throws -> R
    ) throws -> R {
        position += 1 // skip the opening double quote
        let start = position
        var highBits: UInt8 = 0
        while true {
            position = endOfPlainBytes(from: position, highBits: &highBits)
            let byte = bytes[position]
            if byte == .doubleQuote {
                // The string has no escape sequences, so its bytes may be passed to body without copying.
                let stringBytes = UnsafeBufferPointer(start: bytes + start, count: position - start)
                position += 1
                return try body(stringBytes, highBits < 0x80)
            } else if byte == .backslash {
                // The string has escape sequences, so it is unescaped into a separate buffer.
                var unescaped = [UInt8](UnsafeBufferPointer(start: bytes + start, count: position - start))
                try readEscapedString(into: &unescaped)
                return try unescaped.withUnsafeBufferPointer { try body($0, false) }
            } else if byte < 0x20 {
                // Control characters, including the zero sentinel at the end of the data, must be escaped.
                throw syntaxError("unescaped control character in string")
            }
        }
    }

    /// Returns the position of the first quote, backslash, or control character at or after `start`.
    ///
    /// Eight bytes are checked at a time.  All of the bytes passed over are combined into `highBits`.
    @inline(__always)
    private func endOfPlainBytes(from start: Int, highBits: inout UInt8) -> Int {
        let ones: UInt64 = 0x0101_0101_0101_0101
        let highs: UInt64 = 0x8080_8080_8080_8080
        var index = start
        var combined: UInt64 = 0
        // The sentinel follows the last byte, so up to `count + 1` bytes may be read.
        while index + 8 <= count + 1 {
            let word = UInt64(littleEndian: UnsafeRawPointer(bytes + index).loadUnaligned(as: UInt64.self))
            let quotes = word ^ (ones &* UInt64(UInt8.doubleQuote))
            let backslashes = word ^ (ones &* UInt64(UInt8.backslash))
            // The high bit is set in the lowest byte that matches, and possibly in bytes above it.
            let matches = ((quotes &- ones) & ~quotes
                | (backslashes &- ones) & ~backslashes
                | (word &- (ones &* 0x20)) & ~word) & highs
            if matches != 0 {
                let length = matches.trailingZeroBitCount / 8
                if length > 0 { combined |= word << UInt64(64 - 8 * length) }
                index += length
                if combined & highs != 0 { highBits = 0x80 }
                return index
            }
            combined |= word
            index += 8
        }
        if combined & highs != 0 { highBits = 0x80 }
        while bytes[index] >= 0x20, bytes[index] != .doubleQuote, bytes[index] != .backslash {
            highBits |= bytes[index]
            index += 1
        }
        return index
    }

    /// Reads the remainder of a JSON string that contains escape sequences, appending its unescaped bytes to
    /// `unescaped`.
    ///
    /// The current position must be on a backslash within the string.
    private func readEscapedString(into unescaped: inout [UInt8]) throws {
        var highBits: UInt8 = 0
        while true {
            let byte = bytes[position]
            switch byte {
            case .doubleQuote:
                position += 1
                return
            case .backslash:
                position += 1
                let escaped = bytes[position]
                switch escaped {
                case .doubleQuote, .backslash, .forwardSlash: unescaped.append(escaped)
                case .b: unescaped.append(.backspace)
                case .f: unescaped.append(.formFeed)
                case .n: unescaped.append(.lineFeed)
                case .r: unescaped.append(.carriageReturn)
                case .t: unescaped.append(.tab)
                case .u:
                    position += 1
                    let scalar = try readUnicodeEscape()
                    UTF8.encode(scalar) { unescaped.append($0) }
                    continue // readUnicodeEscape() leaves the position after the escape sequence
                default:
                    // Don't advance; the position may be on the zero sentinel.
                    throw syntaxError("invalid escape sequence in string")
                }
                position += 1
            case 0..<0x20:
                throw syntaxError("unescaped control character in string")
            default:
                let start = position
                position = endOfPlainBytes(from: start, highBits: &highBits)
                unescaped.append(contentsOf: UnsafeBufferPointer(start: bytes + start, count: position - start))
            }
        }
    }

    /// Reads the four hex digits of a `\u` escape, plus a following `\u` escape if the first is a UTF-16 high
    /// surrogate, and returns the Unicode scalar they represent.
    ///
    /// The current position must be on the first hex digit.  An unpaired surrogate is replaced with U+FFFD.
    private func readUnicodeEscape() throws -> Unicode.Scalar {
        let first = try readHex4()
        switch first {
        case 0xD800...0xDBFF:
            // High surrogate; must be followed by a low surrogate to form a scalar.
            guard bytes[position] == .backslash, bytes[position + 1] == .u else { return "\u{FFFD}" }
            let savedPosition = position
            position += 2
            let second = try readHex4()
            guard (0xDC00...0xDFFF).contains(second) else {
                // Not a low surrogate.  Return to the second escape, so it is read separately.
                position = savedPosition
                return "\u{FFFD}"
            }
            let value = 0x10000 + ((first - 0xD800) << 10) + (second - 0xDC00)
            return Unicode.Scalar(value) ?? "\u{FFFD}"
        case 0xDC00...0xDFFF:
            // Unpaired low surrogate
            return "\u{FFFD}"
        default:
            return Unicode.Scalar(first) ?? "\u{FFFD}"
        }
    }

    /// Reads four hex digits and returns their value.
    private func readHex4() throws -> UInt32 {
        var value: UInt32 = 0
        for _ in 0..<4 {
            let byte = bytes[position]
            let digit: UInt8
            switch byte {
            case .digit0 ... .digit9: digit = byte - .digit0
            case .A ... .F: digit = byte - .A + 10
            case .a ... .f: digit = byte - .a + 10
            default: throw syntaxError("invalid \\u escape sequence in string")
            }
            value = value << 4 | UInt32(digit)
            position += 1
        }
        return value
    }

    /// Throws if the passed bytes are not valid UTF-8.
    private static func validateUTF8(_ bytes: UnsafeBufferPointer<UInt8>) throws {
        var index = 0
        let count = bytes.count
        while index < count {
            let lead = bytes[index]
            if lead < 0x80 {
                index += 1
                continue
            }
            let length: Int
            var secondMin: UInt8 = 0x80
            var secondMax: UInt8 = 0xBF
            switch lead {
            case 0xC2...0xDF:
                length = 2
            case 0xE0:
                length = 3
                secondMin = 0xA0
            case 0xE1...0xEC, 0xEE...0xEF:
                length = 3
            case 0xED:
                length = 3
                secondMax = 0x9F // exclude UTF-16 surrogates
            case 0xF0:
                length = 4
                secondMin = 0x90
            case 0xF1...0xF3:
                length = 4
            case 0xF4:
                length = 4
                secondMax = 0x8F // exclude scalars above U+10FFFF
            default:
                throw SerializerError("String is not valid UTF-8")
            }
            guard index + length <= count, (secondMin...secondMax).contains(bytes[index + 1]) else {
                throw SerializerError("String is not valid UTF-8")
            }
            for offset in 2..<length where !(0x80...0xBF).contains(bytes[index + offset]) {
                throw SerializerError("String is not valid UTF-8")
            }
            index += length
        }
    }

    /// Returns the index of the member whose name matches `key`, or `nil` if there is none.
    private static func matchMember(key: UnsafeBufferPointer<UInt8>, names: [[UInt8]?], expectedIndex: Int) -> Int? {
        if expectedIndex < names.count, let name = names[expectedIndex], equal(name, key) { return expectedIndex }
        for index in names.indices where index != expectedIndex {
            if let name = names[index], equal(name, key) { return index }
        }
        return nil
    }

    @inline(__always)
    private static func equal(_ name: [UInt8], _ key: UnsafeBufferPointer<UInt8>) -> Bool {
        guard name.count == key.count else { return false }
        return name.withUnsafeBufferPointer { name in
            for index in 0..<name.count where name[index] != key[index] { return false }
            return true
        }
    }

    // MARK: - Numbers

    /// The location of a JSON number in the JSON data.
    private struct Number {
        let start: Int
        let end: Int

        /// `true` if the number has no fraction or exponent.
        let isInteger: Bool
    }

    /// Scans the JSON number at the current position, and returns its location in the JSON bytes.
    ///
    /// Returns `nil` without changing position if the current position is not the start of a number.
    /// Throws if the number is not valid JSON.  When this method returns, the position is just past the number.
    private func scanNumber() throws -> Number? {
        skipWhitespace()
        let start = position
        if bytes[position] == .minus { position += 1 }
        switch bytes[position] {
        case .digit0:
            position += 1
        case .digit1 ... .digit9:
            position += 1
            skipDigits()
        default:
            guard position == start else { throw syntaxError("invalid number") }
            return nil
        }
        var isInteger = true
        if bytes[position] == .period {
            isInteger = false
            position += 1
            guard Self.isDigit(bytes[position]) else { throw syntaxError("invalid number") }
            skipDigits()
        }
        if bytes[position] == .e || bytes[position] == .E {
            isInteger = false
            position += 1
            if bytes[position] == .plus || bytes[position] == .minus { position += 1 }
            guard Self.isDigit(bytes[position]) else { throw syntaxError("invalid number") }
            skipDigits()
        }
        return Number(start: start, end: position, isInteger: isInteger)
    }

    /// Reads an integer of up to 18 digits, which can't overflow, in a single pass.
    ///
    /// Returns `nil` without changing position for anything else, including numbers that aren't valid.
    @inline(__always)
    private func scanShortInteger() -> Int64? {
        var index = position
        let isNegative = bytes[index] == .minus
        if isNegative { index += 1 }
        let start = index
        var value: Int64 = 0
        while Self.isDigit(bytes[index]), index - start < 19 {
            value = value &* 10 &+ Int64(bytes[index] &- .digit0)
            index += 1
        }
        let length = index - start
        guard length > 0, length < 19, length == 1 || bytes[start] != .digit0 else { return nil }
        switch bytes[index] {
        case .period, .e, .E: return nil
        default: break
        }
        position = index
        return isNegative ? -value : value
    }

    @inline(__always)
    private func skipDigits() {
        while Self.isDigit(bytes[position]) { position += 1 }
    }

    @inline(__always)
    private static func isDigit(_ byte: UInt8) -> Bool {
        byte >= .digit0 && byte <= .digit9
    }

    /// Returns the value of the number as an `Int64`, or `nil` if it is out of range.
    ///
    /// A number with a fraction or exponent is truncated toward zero, the same as `NSNumber.int64Value`.
    private func int64Value(_ number: Number) -> Int64? {
        guard number.isInteger else {
            return Int64(exactly: doubleValue(number).rounded(.towardZero))
        }
        var index = number.start
        let isNegative = bytes[index] == .minus
        if isNegative { index += 1 }
        var value: Int64 = 0
        while index < number.end {
            let digit = Int64(bytes[index] - .digit0)
            let (product, productOverflow) = value.multipliedReportingOverflow(by: 10)
            let (sum, sumOverflow) = isNegative
                ? product.subtractingReportingOverflow(digit)
                : product.addingReportingOverflow(digit)
            if productOverflow || sumOverflow { return nil }
            value = sum
            index += 1
        }
        return value
    }

    /// Returns the value of the number as a `Double`.
    private func doubleValue(_ number: Number) -> Double {
        // An integer of 15 or fewer characters is less than 2^53, so it converts exactly.
        if number.isInteger, number.end - number.start <= 15, let int64 = int64Value(number) {
            return Double(int64)
        }
        // The number has already been validated as a JSON number, which Double's initializer always accepts.
        return Double(numberText(number)) ?? .nan
    }

    /// Returns the value of the number as a `BigDecimal`, with the digits and scale as written.
    private func bigDecimalValue(_ number: Number) throws -> BigDecimal {
        let text = numberText(number)
        // A JSON number always fits the BigDecimal grammar, so this only fails for a number that's out of range.
        guard let bigDecimal = try? BigDecimal(text) else {
            throw SerializerError("Number \(text) does not fit a BigDecimal")
        }
        return bigDecimal
    }

    /// Returns the text of the number, as written in the JSON.
    private func numberText(_ number: Number) -> String {
        // A validated JSON number is ASCII, so decoding cannot fail.
        // swiftlint:disable:next optional_data_string_conversion
        String(
            decoding: UnsafeBufferPointer(start: bytes + number.start, count: number.end - number.start),
            as: UTF8.self
        )
    }

    // MARK: - Skipping & validation

    /// Skips the JSON value at the current position, validating it in the process.
    private func skipValue() throws {
        switch peek() {
        case .openingCurlyBrace:
            position += 1
            try enterContainer()
            defer { depth -= 1 }
            if peek() == .closingCurlyBrace {
                position += 1
                return
            }
            while true {
                guard peek() == .doubleQuote else { throw syntaxError("expected object key") }
                try withStringBytes { _ in }
                try expect(.colon, "':'")
                try skipValue()
                switch peek() {
                case .comma:
                    position += 1
                case .closingCurlyBrace:
                    position += 1
                    return
                default:
                    throw syntaxError("expected ',' or '}'")
                }
            }
        case .openingSquareBrace:
            position += 1
            try enterContainer()
            defer { depth -= 1 }
            if peek() == .closingSquareBrace {
                position += 1
                return
            }
            while true {
                try skipValue()
                switch peek() {
                case .comma:
                    position += 1
                case .closingSquareBrace:
                    position += 1
                    return
                default:
                    throw syntaxError("expected ',' or ']'")
                }
            }
        case .doubleQuote:
            try withStringBytes { _ in }
        case .t:
            try consumeLiteral("true")
        case .f:
            try consumeLiteral("false")
        case .n:
            try consumeLiteral("null")
        default:
            guard try scanNumber() != nil else { throw syntaxError("expected JSON value") }
        }
    }

    /// Counts the elements of the JSON array, or members of the JSON object, at the current position.
    ///
    /// Returns `-1` if the value at the current position is not an array or object.
    private func countContainerElements() throws -> Int {
        let isObject: Bool
        switch peek() {
        case .openingCurlyBrace: isObject = true
        case .openingSquareBrace: isObject = false
        default: return -1
        }
        position += 1
        try enterContainer()
        defer { depth -= 1 }
        let closingBrace: UInt8 = isObject ? .closingCurlyBrace : .closingSquareBrace
        if peek() == closingBrace { return 0 }
        var elementCount = 0
        while true {
            if isObject {
                guard peek() == .doubleQuote else { throw syntaxError("expected object key") }
                try withStringBytes { _ in }
                try expect(.colon, "':'")
            }
            try skipValue()
            elementCount += 1
            switch peek() {
            case .comma:
                position += 1
            case closingBrace:
                return elementCount
            default:
                throw syntaxError("expected ',' or closing brace")
            }
        }
    }

    // MARK: - Tokens

    @inline(__always)
    private func skipWhitespace() {
        while true {
            switch bytes[position] {
            case .space, .lineFeed, .carriageReturn, .tab:
                position += 1
            default:
                return
            }
        }
    }

    /// Skips whitespace, then returns the byte at the current position without consuming it.
    @inline(__always)
    private func peek() -> UInt8 {
        skipWhitespace()
        return bytes[position]
    }

    /// Skips whitespace, then consumes the expected byte, throwing if a different byte is found.
    @inline(__always)
    private func expect(_ byte: UInt8, _ description: String) throws {
        guard peek() == byte else { throw syntaxError("expected \(description)") }
        position += 1
    }

    /// Consumes the passed literal (`true`, `false`, or `null`), throwing if it is not at the current position.
    private func consumeLiteral(_ literal: StaticString) throws {
        let literalBytes = UnsafeBufferPointer(start: literal.utf8Start, count: literal.utf8CodeUnitCount)
        // Comparison stops at the first mismatch, so the zero sentinel is never read past.
        for byte in literalBytes {
            guard bytes[position] == byte else { throw syntaxError("invalid literal") }
            position += 1
        }
    }

    /// If the value at the current position is `null`, consumes it and throws `DecodedNull`.
    ///
    /// When this method returns, the current position is on the first byte of the (non-null) value.
    @inline(__always)
    private func nullCheck() throws {
        if peek() == .n {
            try consumeLiteral("null")
            throw DecodedNull()
        }
    }

    @inline(__always)
    private func enterContainer() throws {
        guard depth < Self.maxDepth else {
            throw SerializerError("JSON exceeds the maximum nesting depth of \(Self.maxDepth)")
        }
        depth += 1
    }

    private func syntaxError(_ description: String) -> SerializerError {
        if position >= count {
            SerializerError("Invalid JSON: unexpected end of data")
        } else {
            SerializerError("Invalid JSON at byte offset \(position): \(description)")
        }
    }

    /// Supplies zero/false/empty values for `@required` members that have no `@default`.
    private static let defaultValueDeserializer = DefaultValueDeserializer()
}

/// Collects the elements of a list whose length isn't known.
///
/// Since list elements are read by an unspecialized generic method, appending to an `Array` looks up type metadata
/// at runtime for every element.  Storing elements through a pointer does not.
private struct ElementBuffer<Element> {
    private var elements = UnsafeMutablePointer<Element>.allocate(capacity: 4)
    private var capacity = 4
    private var count = 0

    @inline(__always)
    mutating func append(_ element: Element) {
        if count == capacity { grow() }
        (elements + count).initialize(to: element)
        count += 1
    }

    private mutating func grow() {
        let larger = UnsafeMutablePointer<Element>.allocate(capacity: capacity * 2)
        larger.moveInitialize(from: elements, count: count)
        elements.deallocate()
        elements = larger
        capacity *= 2
    }

    /// Moves the elements to an array of exactly their size, leaving this buffer empty.
    mutating func moveToArray() -> [Element] {
        let count = self.count
        self.count = 0
        return Array(unsafeUninitializedCapacity: count) { buffer, initializedCount in
            if let start = buffer.baseAddress { start.moveInitialize(from: elements, count: count) }
            initializedCount = count
        }
    }

    /// Destroys any remaining elements & frees the buffer.
    func deallocate() {
        elements.deinitialize(count: count)
        elements.deallocate()
    }
}

extension SerializerError {
    static var floatingPointError: Self { SerializerError("Expected number, NaN, Infinity, -Infinity") }
}

// ASCII (and UTF-8) values for significant characters in JSON
private extension UInt8 {
    static let backspace: UInt8 = 0x08
    static let tab: UInt8 = 0x09
    static let lineFeed: UInt8 = 0x0A
    static let formFeed: UInt8 = 0x0C
    static let carriageReturn: UInt8 = 0x0D
    static let space: UInt8 = 0x20
    static let doubleQuote: UInt8 = 0x22
    static let plus: UInt8 = 0x2B
    static let comma: UInt8 = 0x2C
    static let minus: UInt8 = 0x2D
    static let period: UInt8 = 0x2E
    static let forwardSlash: UInt8 = 0x2F
    static let digit0: UInt8 = 0x30
    static let digit1: UInt8 = 0x31
    static let digit9: UInt8 = 0x39
    static let colon: UInt8 = 0x3A
    static let A: UInt8 = 0x41
    static let E: UInt8 = 0x45
    static let F: UInt8 = 0x46
    static let openingSquareBrace: UInt8 = 0x5B
    static let backslash: UInt8 = 0x5C
    static let closingSquareBrace: UInt8 = 0x5D
    static let a: UInt8 = 0x61
    static let b: UInt8 = 0x62
    static let e: UInt8 = 0x65
    static let f: UInt8 = 0x66
    static let n: UInt8 = 0x6E
    static let r: UInt8 = 0x72
    static let t: UInt8 = 0x74
    static let u: UInt8 = 0x75
    static let openingCurlyBrace: UInt8 = 0x7B
    static let closingCurlyBrace: UInt8 = 0x7D
}
