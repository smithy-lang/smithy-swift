//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

@_spi(SchemaBasedSerde)
import class Smithy.DefaultTrait
@_spi(SchemaBasedSerde)
import class Smithy.JSONNameTrait
@_spi(SchemaBasedSerde)
import class Smithy.RequiredTrait
@_spi(SchemaBasedSerde)
import class Smithy.Schema
@_spi(SchemaBasedSerde)
import protocol Smithy.SchemaExtension
@_spi(SchemaBasedSerde)
import var Smithy.schemaExtensionUniqueIndexCounter

/// Stores the data the JSON deserializer needs to match the keys of a JSON object to the members of a
/// structure or union, so that it is computed only once per schema.
///
/// Names are stored as unescaped UTF-8 bytes so that keys may be compared directly against the bytes
/// of the JSON document, without first creating a `String` for each key.
final class StructureMembersExtension: SchemaExtension {

    static let uniqueIndex = schemaExtensionUniqueIndexCounter.getNextIndex()

    /// The members of the structure or union.
    let members: [Schema]

    /// The UTF-8 name of each member, at the same index as the member in `members`.
    ///
    /// The `jsonName` trait is ignored.  If more than one member has the same name, only the first
    /// has a name stored here, since the first member with a matching name is always selected.
    let memberNames: [[UInt8]?]

    /// The UTF-8 JSON name of each member, at the same index as the member in `members`.
    ///
    /// The `jsonName` trait is used for the name when present, else the member name is used.  If more than
    /// one member has the same name, only the first has a name stored here.
    let jsonNames: [[UInt8]?]

    /// The members that are `@required` but have no `@default`.
    ///
    /// These are pre-filled with a zero/false/empty value before the structure is deserialized.
    let requiredMembersWithoutDefault: [Schema]

    init(schema: Schema) {
        let members = schema.members
        self.members = members
        self.memberNames = Self.firstOccurrences(members.map { $0.id.member.map { Array($0.utf8) } })
        self.jsonNames = Self.firstOccurrences(members.map { member in
            (member.getTrait(JSONNameTrait.self)?.name ?? member.id.member).map { Array($0.utf8) }
        })
        self.requiredMembersWithoutDefault = members.filter {
            $0.hasTrait(RequiredTrait.self) && !$0.hasTrait(DefaultTrait.self)
        }
    }

    /// Replaces every name that duplicates an earlier name with `nil`, so that only the first member with a
    /// given name can be matched.
    private static func firstOccurrences(_ names: [[UInt8]?]) -> [[UInt8]?] {
        var seen = Set<[UInt8]>()
        return names.map { name in
            guard let name, seen.insert(name).inserted else { return nil }
            return name
        }
    }
}
