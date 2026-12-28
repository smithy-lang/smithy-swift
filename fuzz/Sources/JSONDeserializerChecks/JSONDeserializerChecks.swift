//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Foundation
@_spi(SchemaBasedSerde) import Smithy
@_spi(SchemaBasedSerde) import SmithyJSON
@_spi(SchemaBasedSerde) import SmithySerialization

/// Describes a property of the JSON deserializer that did not hold for an input.
public struct CheckFailure: Error, CustomStringConvertible {
    public let description: String
}

/// Properties of the JSON deserializer that must hold for any input, whether or not it is valid JSON.
///
/// Besides these, reading the input must never crash or access memory out of bounds.
public enum JSONDeserializerChecks {

    /// Runs all checks on the input.
    /// - Throws: `CheckFailure` if a property does not hold.
    public static func run(_ data: Data) throws {
        let document = Result { try deserializer(data).readDocument(Prelude.documentSchema) }

        try checkSkippingAgrees(data, document)
        try checkFoundationAgrees(data, document)
        for usesJSONNameTrait in [false, true] {
            try checkTypedReadAgrees(data, document, usesJSONNameTrait: usesJSONNameTrait)
        }
        if case .success(let document) = document {
            try checkRoundTrip(document)
        }
    }

    // MARK: - Checks

    /// Values that are skipped are validated the same as values that are read.
    private static func checkSkippingAgrees(_ data: Data, _ document: Result<any SmithyDocument, Error>) throws {
        let object = Result { try EmptyStructure.deserialize(deserializer(data)) }
        let list = Result { try deserializer(data).readList(Prelude.documentSchema) { _ in } }
        let containerSize = try deserializer(data).containerSize

        switch document {
        case .success(let document):
            let isObject = document.type == .map
            let isList = document.type == .list
            try expect(object.isSuccess == isObject, "skipping an object: \(object), but document is \(document.type)")
            // null is read as DecodedNull rather than as a list
            try expect(list.isSuccess == isList, "skipping a list: \(list), but document is \(document.type)")
            if isList {
                let count = try document.asList().count
                try expect(containerSize == count, "containerSize is \(containerSize) for a list of \(count)")
            } else if isObject {
                // Duplicate keys are counted by containerSize, but not by the document
                let count = try document.asStringMap().count
                try expect(containerSize >= count, "containerSize is \(containerSize) for an object of \(count)")
            } else {
                try expect(containerSize == -1, "containerSize is \(containerSize) for \(document.type)")
            }
        case .failure(let error):
            // A number that's too large for a BigDecimal is still valid JSON, so it may be skipped
            guard !isNumberOutOfRange(error) else { return }
            try expect(!object.isSuccess, "object was skipped, but reading it as a document throws \(error)")
            try expect(!list.isSuccess, "list was skipped, but reading it as a document throws \(error)")
        }
    }

    /// Foundation accepts the same JSON, and reads the same values from it.
    ///
    /// Foundation isn't a strict JSON parser, so inputs with a known difference are only partly compared.
    private static func checkFoundationAgrees(_ data: Data, _ document: Result<any SmithyDocument, Error>) throws {
        // On Apple platforms, Foundation has different rules for duplicate keys (the first is used) and nesting
        // (one more level is allowed), so only the open-source Foundation is compared.
        #if !canImport(Darwin)
        guard !data.isEmpty else { return } // The deserializer reads this as an empty object
        guard !data.contains(0) else { return } // Foundation detects UTF-16 & UTF-32
        // Foundation removes a byte order mark from the start of a string
        guard data.dropFirst().range(of: Data([0xEF, 0xBB, 0xBF])) == nil else { return }

        let reference = Result { try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) }
        switch (document, reference) {
        case (.success(let document), .success(let reference)):
            try expect(matches(document, reference), "document \(document) does not match Foundation's \(reference)")
        case (.success(let document), .failure(let error)):
            // Foundation throws for a number that's too large for a Double, and for an unpaired surrogate
            guard !mayExceedDouble(data), !containsSurrogateEscape(data) else { return }
            throw CheckFailure(description: "read \(document), but Foundation throws \(error)")
        case (.failure(let error), .success(let reference)):
            // Foundation allows a comma after the last element or member
            guard !isNumberOutOfRange(error), !mayContainTrailingComma(data) else { return }
            throw CheckFailure(description: "threw \(error), but Foundation reads \(reference)")
        case (.failure, .failure):
            break
        }
        #endif
    }

    /// A structure is only read from valid JSON, has the same values as the document, and is the same when read again.
    private static func checkTypedReadAgrees(
        _ data: Data,
        _ document: Result<any SmithyDocument, Error>,
        usesJSONNameTrait: Bool
    ) throws {
        let subject = try deserializer(data, usesJSONNameTrait: usesJSONNameTrait)
        let structure = Result { try FuzzStructure.deserialize(subject) }
        let second = Result { try FuzzStructure.deserialize(subject) }
        try expect(structure.isSuccess == second.isSuccess, "first read: \(structure), second read: \(second)")

        guard case .success(let structure) = structure, !data.isEmpty else { return }
        switch document {
        case .success(let document):
            try check(structure, matches: document, usesJSONNameTrait: usesJSONNameTrait)
        case .failure(let error):
            try expect(isNumberOutOfRange(error), "read a structure, but reading a document throws \(error)")
        }
    }

    private static func check(
        _ structure: FuzzStructure,
        matches document: any SmithyDocument,
        usesJSONNameTrait: Bool
    ) throws {
        let map = try document.asStringMap()

        // The document has the last value for a duplicated key.  The structure does too, unless that value is null,
        // which is skipped.  So only values that aren't null in the document are compared.
        func compare(_ name: String, _ isEqual: (any SmithyDocument) throws -> Bool) throws {
            guard let value = map[name], !isNull(value) else { return }
            try expect(try isEqual(value), "\(name) of \(structure) does not match \(value)")
        }

        try compare("boolean") { try structure.boolean == $0.asBoolean() }
        try compare(usesJSONNameTrait ? "jsonString" : "string") { try isSame(structure.string, $0.asString()) }
        try compare("blob") { try structure.blob == Data(base64Encoded: $0.asString()) }
        try compare("bigDecimal") { try structure.bigDecimal == $0.asBigDecimalValue() }
        try compare("bigInteger") { try structure.bigInteger == $0.asBigIntegerValue() }
        try compare("required") { try isSame(structure.required, $0.asString()) }
        try compare("document") { value in try structure.document.map { try isSame($0, value) } ?? false }
        try compare("double") { value in
            guard value.type == .bigDecimal else { return structure.double?.isFinite == false }
            return try structure.double == double(value)
        }
        try compare("long") { value in
            // Fractions are truncated
            try structure.long == Int64(exactly: double(value).rounded(.towardZero))
                || structure.long == Int64(value.asBigIntegerValue().description)
        }
        try compare("sparseList") { try structure.sparseList?.count == $0.asList().count }
        try compare("list") { value in
            try structure.list?.count == value.asList().filter { !isNull($0) }.count
        }
        try compare("sparseMap") { try structure.sparseMap?.count == $0.asStringMap().count }
        try compare("map") { value in
            try structure.map?.count == value.asStringMap().filter { !isNull($0.value) }.count
        }
        try compare("structure") { value in
            guard let nested = structure.structure.first else { return false }
            try check(nested, matches: value, usesJSONNameTrait: usesJSONNameTrait)
            return true
        }

        // A required member is filled when it isn't present
        try expect(structure.required != nil, "required member was not filled in \(structure)")
    }

    /// A document is the same after it's serialized & read again.
    private static func checkRoundTrip(_ document: any SmithyDocument) throws {
        // The serializer does not write null documents
        guard !containsNull(document) else { return }
        let serializer = Serializer(usesJSONNameTrait: false)
        try serializer.writeDocument(Prelude.documentSchema, document)
        let result = try deserializer(serializer.data ?? Data()).readDocument(Prelude.documentSchema)
        try expect(isSame(document, result), "\(document) is \(result) after a round trip")
    }

    // MARK: - Comparisons

    private static func isSame(_ lhs: String?, _ rhs: String?) -> Bool {
        // String equality ignores differences in Unicode normalization, so compare bytes
        lhs.map { Array($0.utf8) } == rhs.map { Array($0.utf8) }
    }

    /// Compares documents exactly, including the scale of numbers.
    private static func isSame(_ lhs: any SmithyDocument, _ rhs: any SmithyDocument) throws -> Bool {
        guard lhs.type == rhs.type else { return false }
        switch lhs.type {
        case .map:
            let (lhs, rhs) = (try lhs.asStringMap(), try rhs.asStringMap())
            return try lhs.count == rhs.count && lhs.allSatisfy { key, value in
                try rhs[key].map { try isSame(value, $0) } ?? false
            }
        case .list:
            let (lhs, rhs) = (try lhs.asList(), try rhs.asList())
            return try lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { try isSame($0, $1) }
        case .string:
            return try isSame(lhs.asString(), rhs.asString())
        case .boolean:
            return try lhs.asBoolean() == rhs.asBoolean()
        case .bigDecimal:
            return try lhs.asBigDecimalValue() == rhs.asBigDecimalValue()
        default:
            return isNull(lhs)
        }
    }

    /// Compares a document to a value created by `JSONSerialization`.
    private static func matches(_ document: any SmithyDocument, _ reference: Any) throws -> Bool {
        switch document.type {
        case .map:
            guard let reference = reference as? [String: Any] else { return false }
            let map = try document.asStringMap()
            return try map.count == reference.count && map.allSatisfy { key, value in
                try reference[key].map { try matches(value, $0) } ?? false
            }
        case .list:
            guard let reference = reference as? [Any] else { return false }
            let list = try document.asList()
            return try list.count == reference.count && zip(list, reference).allSatisfy { try matches($0, $1) }
        case .string:
            return try isSame(document.asString(), reference as? String)
        case .boolean:
            return try document.asBoolean() == (reference as? NSNumber)?.boolValue
        case .bigDecimal:
            // Foundation doesn't round a number with many digits to the nearest double
            guard let reference = (reference as? NSNumber)?.doubleValue else { return false }
            let double = try double(document)
            return double == reference || abs(double - reference) <= max(abs(double) * 1e-12, .leastNormalMagnitude)
        default:
            return isNull(document) && reference is NSNull
        }
    }

    // MARK: - Utilities

    private static func deserializer(_ data: Data, usesJSONNameTrait: Bool = false) throws -> Deserializer {
        try Deserializer(usesJSONNameTrait: usesJSONNameTrait, data: data)
    }

    /// The nearest double to a number.  Infinity if it's too large for a double, for which `asDouble()` throws.
    private static func double(_ document: any SmithyDocument) throws -> Double {
        Double(try document.asBigDecimalValue().description) ?? .nan
    }

    private static func isNull(_ document: any SmithyDocument) -> Bool {
        document.type == .structure
    }

    private static func containsNull(_ document: any SmithyDocument) -> Bool {
        if let list = try? document.asList() { return list.contains(where: containsNull) }
        if let map = try? document.asStringMap() { return map.values.contains(where: containsNull) }
        return isNull(document)
    }

    private static func isNumberOutOfRange(_ error: Error) -> Bool {
        "\(error)".contains("does not fit a BigDecimal")
    }

    // The following search the bytes for JSON that Foundation treats differently.  They may also find it inside a string,
    // in which case a comparison is skipped that could have been made.

    private static func containsSurrogateEscape(_ data: Data) -> Bool {
        let bytes = Array(data)
        return bytes.indices.dropLast(2).contains { index in
            bytes[index] == UInt8(ascii: "\\") && bytes[index + 1] == UInt8(ascii: "u")
                && [UInt8(ascii: "d"), UInt8(ascii: "D")].contains(bytes[index + 2])
        }
    }

    private static func mayContainTrailingComma(_ data: Data) -> Bool {
        var previous: UInt8 = 0
        for byte in data where !" \r\n\t".utf8.contains(byte) {
            if previous == UInt8(ascii: ","), "]}".utf8.contains(byte) { return true }
            previous = byte
        }
        return false
    }

    /// Whether there may be a number with an exponent of 3 or more digits, or with 200 or more digits.
    private static func mayExceedDouble(_ data: Data) -> Bool {
        var digitCount = 0
        var isExponent = false
        for byte in data {
            switch byte {
            case UInt8(ascii: "0")...UInt8(ascii: "9"):
                digitCount += 1
                if digitCount >= (isExponent ? 3 : 200) { return true }
            case UInt8(ascii: "e"), UInt8(ascii: "E"):
                isExponent = true
                digitCount = 0
            case UInt8(ascii: "+"), UInt8(ascii: "-"):
                digitCount = 0
            default:
                isExponent = false
                digitCount = 0
            }
        }
        return false
    }

    private static func expect(_ condition: Bool, _ message: @autoclosure () -> String) throws {
        guard condition else { throw CheckFailure(description: message()) }
    }
}

private extension Result {
    var isSuccess: Bool {
        if case .success = self { true } else { false }
    }
}
