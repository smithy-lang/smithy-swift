//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import struct Foundation.Data
import struct Foundation.Date
import class Foundation.JSONSerialization
import class Foundation.NSDecimalNumber
import class Foundation.NSNumber
import class Foundation.NSString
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

@_spi(SchemaBasedSerde)
public final class Deserializer: ShapeDeserializer {
    let value: JSONValue
    let usesJSONNameTrait: Bool
    let usesStringsForBigNumbers: Bool
    let ignoresTimestampFormatTrait: Bool

    /// Creates a JSON deserializer.
    /// - Parameters:
    ///   - usesJSONNameTrait: Whether member names are taken from the `jsonName` trait, when present.
    ///   - usesStringsForBigNumbers: Whether `bigInteger` and `bigDecimal` values may be read from JSON strings,
    ///     which must match the `rpcv2Json` grammar for the type.  JSON numbers are accepted either way.
    ///   - ignoresTimestampFormatTrait: Whether every timestamp is read as epoch-seconds, regardless of the
    ///     `timestampFormat` trait.
    ///   - data: The JSON to read.
    public init(
        usesJSONNameTrait: Bool,
        usesStringsForBigNumbers: Bool = false,
        ignoresTimestampFormatTrait: Bool = false,
        data: Data
    ) throws {
        self.usesJSONNameTrait = usesJSONNameTrait
        self.usesStringsForBigNumbers = usesStringsForBigNumbers
        self.ignoresTimestampFormatTrait = ignoresTimestampFormatTrait
        guard !data.isEmpty else {
            self.value = .object([:])
            return
        }
        let jsonObject = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
        let node = try JSONValue(from: jsonObject)
        self.value = node
    }

    init(usesJSONNameTrait: Bool, usesStringsForBigNumbers: Bool, ignoresTimestampFormatTrait: Bool, node: JSONValue) {
        self.usesJSONNameTrait = usesJSONNameTrait
        self.usesStringsForBigNumbers = usesStringsForBigNumbers
        self.ignoresTimestampFormatTrait = ignoresTimestampFormatTrait
        self.value = node
    }

    /// A deserializer with the same settings as this one, for a value inside this one.
    private func child(_ node: JSONValue) -> Deserializer {
        Deserializer(
            usesJSONNameTrait: usesJSONNameTrait,
            usesStringsForBigNumbers: usesStringsForBigNumbers,
            ignoresTimestampFormatTrait: ignoresTimestampFormatTrait,
            node: node
        )
    }

    public func readStruct<T>(_ schema: Schema, _ value: inout T) throws where T: DeserializableStruct {
        try nullCheck()
        guard case .object(let object) = self.value else { throw SerializerError("Expected object") }
        let memberSchemas = schema.members

        // Pre-fill members that have the required trait but no default with a zero/false/empty value.
        for member in memberSchemas where member.hasTrait(RequiredTrait.self) && !member.hasTrait(DefaultTrait.self) {
            try value.deserializeMember(member, Self.defaultValueDeserializer)
        }

        // Iterate over JSON elements of object & call consumer with the appropriate member.
        for (key, val) in object where val != .null { // skip null values in structures
            guard let memberSchema = try match(key: key, memberSchemas: memberSchemas) else { continue }
            let memberDeserializer = child(val)
            try value.deserializeMember(memberSchema, memberDeserializer)
        }
    }

    public func readList<E>(_ schema: Schema, _ consumer: (any ShapeDeserializer) throws -> E) throws -> [E] {
        try nullCheck()
        guard case .list(let list) = value else { throw SerializerError("Expected list") }
        return try list.compactMap {
            do {
                return try consumer(child($0))
            } catch is DecodedNull {
                // JSON deserializer "tolerates" nulls in non-sparse lists.
                // This nil will be compacted out of the returned list.
                return nil
            }
        }
    }

    public func readMap<V>(_ schema: Schema, _ consumer: (any ShapeDeserializer) throws -> V) throws -> [String: V] {
        try nullCheck()
        guard case .object(let map) = value else { throw SerializerError("Expected map") }
        return try map.compactMapValues {
            do {
                return try consumer(child($0))
            } catch is DecodedNull {
                // JSON deserializer "tolerates" nulls in non-sparse maps.
                // This nil will be compacted out of the returned map.
                return nil
            }
        }
    }

    public func readBoolean(_ schema: Schema) throws -> Bool {
        try nullCheck()
        guard case .bool(let bool) = value else { throw SerializerError("Expected bool") }
        return bool
    }

    public func readBlob(_ schema: Schema) throws -> Data {
        try nullCheck()
        guard case .string(let string) = value else { throw SerializerError("Expected string") }
        guard let data = Data(base64Encoded: string) else { throw SerializerError("String is not valid base64") }
        return data
    }

    public func readByte(_ schema: Schema) throws -> Int8 {
        try nullCheck()
        guard case .number(let number) = value else { throw SerializerError("Expected number") }
        guard let byte = Int8(exactly: number.intValue) else { throw SerializerError("Number is not Int8") }
        return byte
    }

    public func readShort(_ schema: Schema) throws -> Int16 {
        try nullCheck()
        guard case .number(let number) = value else { throw SerializerError("Expected number") }
        guard let short = Int16(exactly: number.intValue) else { throw SerializerError("Number is not Int16") }
        return short
    }

    public func readInteger(_ schema: Schema) throws -> Int32 {
        try nullCheck()
        guard case .number(let number) = value else { throw SerializerError("Expected number") }
        guard let int = Int32(exactly: number.intValue) else { throw SerializerError("Number is not Int32") }
        return int
    }

    public func readLong(_ schema: Schema) throws -> Int64 {
        try nullCheck()
        guard case .number(let number) = value else { throw SerializerError("Expected number") }
        guard let int = Int64(exactly: number.int64Value) else { throw SerializerError("Number is not Int64") }
        return int
    }

    public func readFloat(_ schema: Schema) throws -> Float {
        try nullCheck()
        switch value {
        case .number(let number):
            return Float(number.doubleValue)
        case .string(let string):
            return try floatingPointValue(string: string)
        default:
            throw SerializerError.floatingPointError
        }
    }

    public func readDouble(_ schema: Schema) throws -> Double {
        try nullCheck()
        switch value {
        case .number(let number):
            return number.doubleValue
        case .string(let string):
            return try floatingPointValue(string: string)
        default:
            throw SerializerError.floatingPointError
        }
    }

    private func floatingPointValue<T: FloatingPoint>(string: String) throws -> T {
        switch string {
        case "NaN":
            return T.nan
        case "Infinity":
            return T.infinity
        case "-Infinity":
            return -T.infinity
        default:
            throw SerializerError.floatingPointError
        }
    }

    // JSON-based protocols other than rpcv2Json write bigInteger & bigDecimal as JSON numbers.  JSONSerialization,
    // which parses them, may have already rounded a number that doesn't fit its fixed-width types; that loss is
    // accepted in these protocols, so the number is read from whatever JSONSerialization retained.  rpcv2Json writes
    // them as strings, which keep every digit.

    public func readBigInteger(_ schema: Schema) throws -> BigInteger {
        try nullCheck()
        if usesStringsForBigNumbers, case .string(let string) = value {
            guard BigNumberGrammar.isBigInteger(string) else {
                throw SerializerError("String \"\(string)\" is not a bigInteger")
            }
            return try BigInteger(string)
        }
        guard case .number(let number) = value else { throw SerializerError("Expected number") }

        // A number that JSONSerialization read as an integer, or as a decimal that it holds exactly, has the
        // digits that were sent.
        let isDouble = !(number is NSDecimalNumber) && ["d", "f"].contains(String(cString: number.objCType))
        if !isDouble, let bigInteger = try? BigInteger(number.stringValue) { return bigInteger }

        // A number held as a Double may have been rounded, and the platform decides how its text is written, e.g.
        // "1e+20" or "100000000000000000000".  The Double's shortest text is the same everywhere.
        let text = "\(number.doubleValue)"
        guard let wholeNumber = Self.wholeNumber(fromDoubleText: text) else {
            throw SerializerError("Number \(number.stringValue) is not a whole number that can be read exactly")
        }
        return try BigInteger(wholeNumber)
    }

    /// Expands the shortest text of a double, e.g. "1.5e+20" or "5.0", to the digits of a whole number.
    ///
    /// A double prints the fewest digits that identify it, so a number of up to 15 significant digits is what was
    /// sent.  A longer one may have been rounded when it was parsed, and is rejected rather than returned with digits
    /// that were never sent.  Returns `nil` for a number that isn't whole or can't be trusted.
    private static func wholeNumber(fromDoubleText text: String) -> String? {
        let parts = text.lowercased().split(separator: "e", maxSplits: 1)
        guard let exponent = parts.count == 2 ? Int(parts[1]) : (parts.count == 1 ? 0 : nil) else { return nil }
        let isNegative = parts[0].hasPrefix("-")
        let mantissa = parts[0].drop { $0 == "-" || $0 == "+" }
        let pieces = mantissa.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        let fraction = pieces.count > 1 ? pieces[1] : ""
        var digits = String((pieces[0] + fraction).drop { $0 == "0" })
        var shift = exponent - fraction.count
        while shift < 0, digits.hasSuffix("0") {
            digits.removeLast()
            shift += 1
        }
        guard digits.count <= 15, shift >= 0, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        if digits.isEmpty { return "0" }
        return (isNegative ? "-" : "") + digits + String(repeating: "0", count: shift)
    }

    public func readBigDecimal(_ schema: Schema) throws -> BigDecimal {
        try nullCheck()
        if usesStringsForBigNumbers, case .string(let string) = value {
            guard BigNumberGrammar.isBigDecimal(string) else {
                throw SerializerError("String \"\(string)\" is not a bigDecimal")
            }
            return try BigDecimal(string)
        }
        guard case .number(let number) = value else { throw SerializerError("Expected number") }
        let text = number.stringValue
        guard let bigDecimal = try? BigDecimal(text) else { throw SerializerError("Number \(text) is not a decimal") }
        return bigDecimal
    }

    public func readString(_ schema: Schema) throws -> String {
        try nullCheck()
        guard case .string(let string) = value else { throw SerializerError("Expected string") }
        return string
    }

    public func readDocument(_ schema: Schema) throws -> any SmithyDocument {
        switch value {
        case .object(let object):
            let mapValueSchema = schema.value
            let documentObject = try object.mapValues { value in
                let deserializer = child(value)
                return try deserializer.readDocument(mapValueSchema)
            }
            return StringMapDocument(value: documentObject)
        case .list(let list):
            let listMemberSchema = schema.member
            let documentList = try list.map { value in
                let deserializer = child(value)
                return try deserializer.readDocument(listMemberSchema)
            }
            return ListDocument(value: documentList)
        case .number(let number):
            // JSONSerialization may have rounded a number it can't hold exactly
            guard let decimal = try? BigDecimal(number.stringValue) else {
                throw SerializerError("Number \(number.stringValue) is not a decimal")
            }
            return BigDecimalDocument(value: decimal)
        case .bool(let bool):
            return BooleanDocument(value: bool)
        case .string(let string):
            return StringDocument(value: string)
        case .null:
            return NullDocument()
        }
    }

    public func readTimestamp(_ schema: Schema) throws -> Date {
        try nullCheck()
        let timestampFormat: TimestampFormat = ignoresTimestampFormatTrait
            ? .epochSeconds
            : schema.getTrait(TimestampFormatTrait.self)?.format ?? .epochSeconds
        switch timestampFormat {
        case .dateTime, .httpDate:
            return try readTimestampString(format: timestampFormat, value: self.value)
        case .epochSeconds:
            guard case .number(let number) = value else {
                throw SerializerError("Expected number for epochSeconds timestamp")
            }
            return Date(timeIntervalSince1970: number.doubleValue)
        }
    }

    private func readTimestampString(format: TimestampFormat, value: JSONValue) throws -> Date {
        guard case .string(let string) = value else {
            throw SerializerError("Expected string for timestamp format \(format)")
        }
        guard let date = TimestampFormatter(format: format).date(from: string) else {
            throw SerializerError("Timestamp string \"\(string)\" is invalid for type \(format)")
        }
        return date
    }

    public var containerSize: Int {
        switch value {
        case .object(let object):
            return object.count
        case .list(let list):
            return list.count
        default:
            return -1
        }
    }

    public var mediaType: String? { "application/json" }

    // MARK: - Private methods

    /// Supplies zero/false/empty values for `@required` members that have no `@default`.
    private static let defaultValueDeserializer = DefaultValueDeserializer()

    private func match(key: String, memberSchemas: [Schema]) throws -> Schema? {
        memberSchemas.first { memberSchema in
            if usesJSONNameTrait, let jsonNameTrait = memberSchema.getTrait(JSONNameTrait.self) {
                jsonNameTrait.name == key
            } else {
                memberSchema.id.member == key
            }
        }
    }

    private func nullCheck() throws {
        if case .null = self.value {
            throw DecodedNull()
        }
    }
}

extension SerializerError {
    static var floatingPointError: Self { SerializerError("Expected number, NaN, Infinity, -Infinity") }
}
