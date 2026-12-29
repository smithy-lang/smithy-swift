//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

@_spi(SchemaBasedSerde)
import class Smithy.Schema
@_spi(SchemaBasedSerde)
import protocol Smithy.SchemaExtension
@_spi(SchemaBasedSerde)
import var Smithy.schemaExtensionUniqueIndexCounter

/// Stores the serialized JSON keys for all of the members of a structure or union.
///
/// Reading a schema extension takes a lock.  By storing the keys for all members together on the
/// structure's schema, the serializer takes that lock once for a structure instead of once for
/// each of its members.
final class StructureKeysExtension: SchemaExtension {

    /// The JSON keys for a single member.
    ///
    /// Keys are stored as a leading comma, followed by the bytes described on ``MemberNameExtension``.
    /// To write the first member of a structure, skip the first byte.
    struct MemberKeys {
        /// Identifies the member schema that these keys were created from.
        let schemaID: ObjectIdentifier

        /// The key to use when the `jsonName` trait is ignored.
        let memberName: [UInt8]

        /// The key to use when the `jsonName` trait is respected.
        let jsonName: [UInt8]
    }

    static let uniqueIndex = schemaExtensionUniqueIndexCounter.getNextIndex()

    /// The keys for each member, in the same order as the schema's members.
    let members: [MemberKeys]

    init(schema: Schema) throws {
        self.members = try schema.members.map { member in
            // These extensions are not stored on the member, since they would duplicate the keys stored here
            let memberName = try MemberNameExtension(schema: member).name ?? []
            let jsonName = try JSONNameExtension(schema: member).name ?? []
            let memberNameKey = [Serializer.comma] + memberName
            return MemberKeys(
                schemaID: ObjectIdentifier(member),
                memberName: memberNameKey,
                // Share storage between the two keys when they are the same
                jsonName: jsonName == memberName ? memberNameKey : [Serializer.comma] + jsonName
            )
        }
    }
}
