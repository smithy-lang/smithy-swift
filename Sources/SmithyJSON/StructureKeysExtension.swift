//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

@_spi(SchemaBasedSerde)
import class Smithy.JSONNameTrait
@_spi(SchemaBasedSerde)
import class Smithy.Schema
@_spi(SchemaBasedSerde)
import protocol Smithy.SchemaExtension
@_spi(SchemaBasedSerde)
import var Smithy.schemaExtensionUniqueIndexCounter

/// Stores the serialized JSON keys for all of the members of a structure or union, so that they are
/// created only once per schema.
///
/// Reading a schema extension takes a lock.  By storing the keys for all members together on the
/// structure's schema, the serializer takes that lock once for a structure instead of once for
/// each of its members.
final class StructureKeysExtension: SchemaExtension {

    /// The JSON keys for a single member.
    ///
    /// Each key is the UTF-8 bytes for a comma, the name as a JSON string (surrounded by double quotes, and
    /// with characters escaped as needed), and a colon.  To write the first member of a structure, skip
    /// the comma.
    struct MemberKeys {
        /// Identifies the member schema that these keys were created from.
        let schemaID: ObjectIdentifier

        /// The key to use when the `jsonName` trait is ignored.
        let memberName: [UInt8]

        /// The key to use when the `jsonName` trait is respected.
        ///
        /// Uses the trait's name when present, else the member name.
        let jsonName: [UInt8]

        init(member: Schema) throws {
            self.schemaID = ObjectIdentifier(member)
            self.memberName = try Serializer.writeKey(name: member.id.member)
            if let jsonName = member.getTrait(JSONNameTrait.self)?.name {
                self.jsonName = try Serializer.writeKey(name: jsonName)
            } else {
                self.jsonName = memberName
            }
        }
    }

    static let uniqueIndex = schemaExtensionUniqueIndexCounter.getNextIndex()

    /// The keys for each member, in the same order as the schema's members.
    let members: [MemberKeys]

    init(schema: Schema) throws {
        self.members = try schema.members.map { try MemberKeys(member: $0) }
    }
}
