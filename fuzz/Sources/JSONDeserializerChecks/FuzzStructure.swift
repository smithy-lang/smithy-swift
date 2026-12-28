//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import struct Foundation.Data
import struct Foundation.Date
@_spi(SchemaBasedSerde) import Smithy
@_spi(SchemaBasedSerde) import SmithySerialization

/// A structure with a member of every type that the JSON deserializer reads.
///
/// This is written the way that code-generated structures are, but by hand, so that the fuzzer builds without
/// generating code.
struct FuzzStructure: DeserializableStruct {
    var boolean: Bool?
    var string: String?
    var blob: Data?
    var byte: Int8?
    var short: Int16?
    var integer: Int32?
    var long: Int64?
    var float: Float?
    var double: Double?
    var bigInteger: BigInteger?
    var bigDecimal: BigDecimal?
    var document: (any SmithyDocument)?
    var dateTime: Date?
    var httpDate: Date?
    var epochSeconds: Date?
    var list: [Int32]?
    var sparseList: [Int32?]?
    var map: [String: String]?
    var sparseMap: [String: String?]?
    var structureList: [FuzzStructure]?
    var structureMap: [String: FuzzStructure]?
    var required: String?
    // An array, since a structure can't store itself.  Has at most one element.
    var structure: [FuzzStructure] = []

    static func deserialize(_ deserializer: any ShapeDeserializer) throws -> FuzzStructure {
        var value = FuzzStructure()
        try deserializer.readStruct(FuzzSchemas.structure, &value)
        return value
    }

    mutating func deserializeMember(_ schema: Schema, _ deserializer: any ShapeDeserializer) throws {
        switch schema.index {
        case 0: boolean = try deserializer.readBoolean(schema)
        case 1: string = try deserializer.readString(schema)
        case 2: blob = try deserializer.readBlob(schema)
        case 3: byte = try deserializer.readByte(schema)
        case 4: short = try deserializer.readShort(schema)
        case 5: integer = try deserializer.readInteger(schema)
        case 6: long = try deserializer.readLong(schema)
        case 7: float = try deserializer.readFloat(schema)
        case 8: double = try deserializer.readDouble(schema)
        case 9: bigInteger = try deserializer.readBigInteger(schema)
        case 10: bigDecimal = try deserializer.readBigDecimal(schema)
        case 11: document = try deserializer.readDocument(schema)
        case 12: dateTime = try deserializer.readTimestamp(schema)
        case 13: httpDate = try deserializer.readTimestamp(schema)
        case 14: epochSeconds = try deserializer.readTimestamp(schema)
        case 15: list = try deserializer.readList(schema) { try $0.readInteger(schema.member) }
        case 16: sparseList = try deserializer.readSparseList(schema) { try $0.readInteger(schema.member) }
        case 17: map = try deserializer.readMap(schema) { try $0.readString(schema.value) }
        case 18: sparseMap = try deserializer.readSparseMap(schema) { try $0.readString(schema.value) }
        case 19: structureList = try deserializer.readList(schema) { try FuzzStructure.deserialize($0) }
        case 20: structureMap = try deserializer.readMap(schema) { try FuzzStructure.deserialize($0) }
        case 21: required = try deserializer.readString(schema)
        case 22: structure = [try FuzzStructure.deserialize(deserializer)]
        default: break
        }
    }
}

/// A structure with no members, so that everything in a JSON object is skipped.
struct EmptyStructure: DeserializableStruct {

    static func deserialize(_ deserializer: any ShapeDeserializer) throws -> EmptyStructure {
        var value = EmptyStructure()
        try deserializer.readStruct(FuzzSchemas.empty, &value)
        return value
    }

    mutating func deserializeMember(_ schema: Schema, _ deserializer: any ShapeDeserializer) throws {}
}

enum FuzzSchemas {

    static let empty = Schema(id: .init("smithy.swift.fuzz", "Empty"), type: .structure)

    /// The schema for ``FuzzStructure``.  Members are in the order of the indices in its `deserializeMember`.
    static let structure: Schema = Schema(
        id: .init("smithy.swift.fuzz", "FuzzStructure"),
        type: .structure,
        members: [
            member(0, "boolean", Prelude.booleanSchema),
            member(1, "string", Prelude.stringSchema, [jsonName("jsonString")]),
            member(2, "blob", Prelude.blobSchema),
            member(3, "byte", Prelude.byteSchema),
            member(4, "short", Prelude.shortSchema),
            member(5, "integer", Prelude.integerSchema),
            member(6, "long", Prelude.longSchema),
            member(7, "float", Prelude.floatSchema),
            member(8, "double", Prelude.doubleSchema),
            member(9, "bigInteger", Prelude.bigIntegerSchema),
            member(10, "bigDecimal", Prelude.bigDecimalSchema),
            member(11, "document", Prelude.documentSchema),
            member(12, "dateTime", Prelude.timestampSchema, [timestampFormat("date-time")]),
            member(13, "httpDate", Prelude.timestampSchema, [timestampFormat("http-date")]),
            member(14, "epochSeconds", Prelude.timestampSchema, [timestampFormat("epoch-seconds")]),
            member(15, "list", integerList),
            member(16, "sparseList", integerList),
            member(17, "map", stringMap),
            member(18, "sparseMap", stringMap),
            member(19, "structureList", integerList),
            member(20, "structureMap", stringMap),
            member(21, "required", Prelude.stringSchema, [RequiredTrait()]),
            member(22, "structure", structure),
        ]
    )

    // The JSON deserializer doesn't use a collection's schema, so these are also used for collections of structures.

    private static let integerList = Schema(
        id: .init("smithy.swift.fuzz", "IntegerList"),
        type: .list,
        members: [
            Schema(
                id: .init("smithy.swift.fuzz", "IntegerList", "member"),
                type: .integer,
                containerType: .list,
                target: Prelude.integerSchema,
                index: 0
            ),
        ]
    )

    private static let stringMap = Schema(
        id: .init("smithy.swift.fuzz", "StringMap"),
        type: .map,
        members: ["key", "value"].enumerated().map { index, name in
            Schema(
                id: .init("smithy.swift.fuzz", "StringMap", name),
                type: .string,
                containerType: .map,
                target: Prelude.stringSchema,
                index: index
            )
        }
    )

    private static func member(
        _ index: Int,
        _ name: String,
        _ target: @Sendable @escaping @autoclosure () -> Schema,
        _ traits: [any Trait] = []
    ) -> Schema {
        // `structure` targets itself, so its type can't be read while it's being created
        let type = name == "structure" ? .structure : target().type
        return Schema(
            id: .init("smithy.swift.fuzz", "FuzzStructure", name),
            type: type,
            traits: TraitCollection(traits: traits),
            containerType: .structure,
            target: target(),
            index: index
        )
    }

    // The trait values below are all valid

    private static func jsonName(_ name: String) -> any Trait {
        try! JSONNameTrait(node: .string(name))
    }

    private static func timestampFormat(_ format: String) -> any Trait {
        try! TimestampFormatTrait(node: .string(format))
    }
}
