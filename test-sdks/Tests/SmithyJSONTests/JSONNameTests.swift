//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
@_spi(SchemaBasedSerde) import Smithy
@_spi(SchemaBasedSerde) @testable import SmithyJSON
@_spi(SchemaBasedSerde) import JSONNameTestSDK

final class JSONNameTests: XCTestCase {

    func test_jsonNameSerialize_serializesMemberNameWhenDisabled() throws {
        let subject = Serializer(usesJSONNameTrait: false)
        let input = JSONNameMembersInput(original: "abc")
        try input.serialize(subject)
        let data = try subject.data
        XCTAssertEqual(data, Data(#"{"original":"abc"}"#.utf8))
    }

    func test_jsonNameSerialize_serializesJSONNameWhenEnabled() throws {
        let subject = Serializer(usesJSONNameTrait: true)
        let input = JSONNameMembersInput(original: "abc")
        try input.serialize(subject)
        let data = try subject.data
        XCTAssertEqual(data, Data(#"{"modified":"abc"}"#.utf8))
    }

    // A member with no jsonName trait falls back to the member name in both modes.  Each mode reads a
    // separate stored key, so both modes are covered here.

    func test_jsonNameSerialize_serializesMemberNameWithoutJSONNameTraitWhenEnabled() throws {
        let subject = Serializer(usesJSONNameTrait: true)
        try JSONNameMembersInput(unmodified: "abc").serialize(subject)
        XCTAssertEqual(try subject.data, Data(#"{"unmodified":"abc"}"#.utf8))
    }

    func test_jsonNameSerialize_serializesMemberNameWithoutJSONNameTraitWhenDisabled() throws {
        let subject = Serializer(usesJSONNameTrait: false)
        try JSONNameMembersInput(unmodified: "abc").serialize(subject)
        XCTAssertEqual(try subject.data, Data(#"{"unmodified":"abc"}"#.utf8))
    }

    func test_jsonNameSerialize_serializesBothTraitedAndUntraitedMembersWhenEnabled() throws {
        let subject = Serializer(usesJSONNameTrait: true)
        try JSONNameMembersInput(original: "abc", unmodified: "def").serialize(subject)
        XCTAssertEqual(try subject.data, Data(#"{"modified":"abc","unmodified":"def"}"#.utf8))
    }

    func test_jsonNameDeserialize_deserializesMemberNameWhenDisabled() throws {
        let data = Data(#"{"original":"abc"}"#.utf8)
        let subject = try Deserializer(usesJSONNameTrait: false, data: data)
        let output = try JSONNameMembersOutput.deserialize(subject)
        XCTAssertEqual(output.original, "abc")
    }

    func test_jsonNameDeserialize_deserializesJSONNameWhenEnabled() throws {
        let data = Data(#"{"modified":"abc"}"#.utf8)
        let subject = try Deserializer(usesJSONNameTrait: true, data: data)
        let output = try JSONNameMembersOutput.deserialize(subject)
        XCTAssertEqual(output.original, "abc")
    }

    // MARK: - Cached member name reuse

    // Schemas are static & shared, and the serializer caches the serialized JSON keys for a structure's
    // members on its schema the first time that structure is written.  StructureKeysExtension holds the
    // keys for both settings of `usesJSONNameTrait`, so the setting used by whichever serializer writes
    // first must not affect the output of any later serializer using the other setting.

    func test_jsonNameSerialize_doesNotLetADisabledSerializerPoisonTheCacheForAnEnabledOne() throws {
        let input = JSONNameMembersInput(original: "abc")

        // Populate the cache with jsonName disabled, then read it back with jsonName enabled.
        let first = Serializer(usesJSONNameTrait: false)
        try input.serialize(first)
        XCTAssertEqual(try first.data, Data(#"{"original":"abc"}"#.utf8))

        let second = Serializer(usesJSONNameTrait: true)
        try input.serialize(second)
        XCTAssertEqual(try second.data, Data(#"{"modified":"abc"}"#.utf8))
    }

    func test_jsonNameSerialize_doesNotLetAnEnabledSerializerPoisonTheCacheForADisabledOne() throws {
        let input = JSONNameMembersInput(original: "abc")

        // Populate the cache with jsonName enabled, then read it back with jsonName disabled.
        let first = Serializer(usesJSONNameTrait: true)
        try input.serialize(first)
        XCTAssertEqual(try first.data, Data(#"{"modified":"abc"}"#.utf8))

        let second = Serializer(usesJSONNameTrait: false)
        try input.serialize(second)
        XCTAssertEqual(try second.data, Data(#"{"original":"abc"}"#.utf8))
    }

    func test_jsonNameSerialize_reusesTheCachedKeyAcrossRepeatedSerializations() throws {
        // Serializing the same member repeatedly must be stable; the 2nd & later writes read
        // the key from the cache rather than recomputing it.
        for _ in 0..<3 {
            let subject = Serializer(usesJSONNameTrait: true)
            try JSONNameMembersInput(original: "abc").serialize(subject)
            XCTAssertEqual(try subject.data, Data(#"{"modified":"abc"}"#.utf8))
        }
        for _ in 0..<3 {
            let subject = Serializer(usesJSONNameTrait: false)
            try JSONNameMembersInput(original: "abc").serialize(subject)
            XCTAssertEqual(try subject.data, Data(#"{"original":"abc"}"#.utf8))
        }
    }

    func test_jsonNameSerialize_doesNotLetTheModesPoisonEachOtherForAnUntraitedMember() throws {
        // Both modes resolve an untraited member to the same key.  Alternate between the modes to
        // confirm that neither affects the other.
        let input = JSONNameMembersInput(unmodified: "abc")
        let expected = Data(#"{"unmodified":"abc"}"#.utf8)

        let first = Serializer(usesJSONNameTrait: false)
        try input.serialize(first)
        XCTAssertEqual(try first.data, expected)

        // Reads back with the other mode.
        let second = Serializer(usesJSONNameTrait: true)
        try input.serialize(second)
        XCTAssertEqual(try second.data, expected)

        // Confirm that the first mode still uses the right key.
        let third = Serializer(usesJSONNameTrait: false)
        try input.serialize(third)
        XCTAssertEqual(try third.data, expected)
    }

    // MARK: - Escaping of member names

    // A key is built by running the name through the serializer's own string writer, so
    // names containing characters that JSON requires be escaped must come back escaped.  No model
    // in the test SDKs uses such a jsonName, so build the member schema directly.

    func test_jsonNameSerialize_escapesSpecialCharactersInAJSONName() throws {
        let member = Schema(
            id: .init("ns.test", "Struct", "plainName"),
            type: .string,
            traits: TraitCollection(traits: [try JSONNameTrait(node: .string("we\"ird\\na\tme"))]),
            containerType: .structure,
            index: 0
        )

        // Write the member on its own, not as part of a structure, so its keys are not cached.
        let enabled = Serializer(usesJSONNameTrait: true)
        try enabled.writeString(member, "v")
        XCTAssertEqual(try enabled.data, Data(#""we\"ird\\na\tme":"v""#.utf8))

        // The member name itself needs no escaping.
        let disabled = Serializer(usesJSONNameTrait: false)
        try disabled.writeString(member, "v")
        XCTAssertEqual(try disabled.data, Data(#""plainName":"v""#.utf8))

        // The keys that are cached for a structure are escaped in the same way.
        let structure = Schema(id: .init("ns.test", "Struct"), type: .structure, members: [member])
        let keys = try XCTUnwrap(StructureKeysExtension(schema: structure).members.first)
        XCTAssertEqual(keys.jsonName, Array(#","we\"ird\\na\tme":"#.utf8))
        XCTAssertEqual(keys.memberName, Array(#","plainName":"#.utf8))
    }

    // MARK: - Size of cached member names

    // A cached key lives as long as its schema, which is usually for the life of the process.  It
    // must not hold on to the large buffer of the serializer that was used to create it.

    func test_cachedMemberName_doesNotRetainTheSerializersBuffer() throws {
        let trait = try JSONNameTrait(node: .string("jsonName"))
        let member = Schema(
            id: .init("ns.test", "Struct", "plainName"),
            type: .string,
            traits: TraitCollection(traits: [trait]),
            containerType: .structure,
            index: 0
        )
        let structure = Schema(id: .init("ns.test", "Struct"), type: .structure, members: [member])

        let keys = try XCTUnwrap(StructureKeysExtension(schema: structure).members.first)
        XCTAssertEqual(keys.memberName, Array(#","plainName":"#.utf8))
        XCTAssertLessThan(keys.memberName.capacity, 128)
        XCTAssertEqual(keys.jsonName, Array(#","jsonName":"#.utf8))
        XCTAssertLessThan(keys.jsonName.capacity, 128)
    }

    func test_jsonNameSerialize_isThreadSafeWhenBothModesRaceToPopulateTheCache() throws {
        // Both modes race to create & store the cached keys on the same shared structure schema.
        // Every serialization must still produce the key matching its own setting.
        let expectedWithJSONName = Data(#"{"modified":"abc"}"#.utf8)
        let expectedWithoutJSONName = Data(#"{"original":"abc"}"#.utf8)

        DispatchQueue.concurrentPerform(iterations: 500) { iteration in
            let usesJSONNameTrait = iteration % 2 == 0
            let subject = Serializer(usesJSONNameTrait: usesJSONNameTrait)
            do {
                try JSONNameMembersInput(original: "abc").serialize(subject)
                XCTAssertEqual(
                    try subject.data,
                    usesJSONNameTrait ? expectedWithJSONName : expectedWithoutJSONName
                )
            } catch {
                XCTFail("Serialization failed: \(error)")
            }
        }
    }
}
