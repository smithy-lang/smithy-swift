//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import enum Smithy.Node
@_spi(SchemaBasedSerde)
import protocol Smithy.RuntimeTrait
@_spi(SchemaBasedSerde)
import struct Smithy.ShapeID
import enum Smithy.ShapeType
@_spi(SchemaBasedSerde)
import protocol Smithy.Trait

/// A generator for the `Schemas.swift`
package struct SchemasCodegen {

    package init() {}

    /// Generates the `Schemas.swift` file for a modeled service.
    /// - Parameter ctx: The generation context to be used for codegen.
    /// - Returns: The contents of the `Schemas.swift` source file.
    package func generate(ctx: GenerationContext) throws -> String {
        let writer = SwiftWriter()
        // Many runtime trait types will likely be instantiated in this file,
        // along with other fundamental types in Smithy.  So import entire module.
        writer.write("@_spi(SchemaBasedSerde)")
        writer.write("import Smithy")
        writer.write("")

        // Get all operations, sorted
        let sortedOperationShapes = ctx.model.allShapesSorted
            .filter { $0.type == .operation }

        // Get the rest of the shapes, sorted
        let sortedModelShapes: [Shape] = ctx.model.allShapesSorted
            .filter { ![ShapeType.service, .resource, .operation, .member].contains($0.type) }
            .filter { $0.id.namespace != "smithy.api" }

        // Combine shapes in order: service, operations sorted, models sorted
        let allShapes = [ctx.service] + sortedOperationShapes + sortedModelShapes

        // Render a global constant for each shape's schema.
        for shape in allShapes {
            // If the type is not made explicit, a schema can get a "circular reference" compile error
            // when schema target causes a reference cycle.
            // This must be a vagary of the Swift expression type checking system
            let declaration = try "let \(shape.schemaVarName): Smithy.Schema ="

            let members = try memberShapes(for: shape)
            if members.isEmpty {
                try writeSchema(writer: writer, openWith: "\(declaration) Smithy.Schema(", shape: shape)
            } else {
                // A shape with members gets its schema from a function that creates the member schemas too.
                //
                // Member schemas aren't global constants because the time the Swift compiler takes to compile
                // a file is quadratic in its number of globals, and most of a service's shapes are members.
                //
                // Each member schema is appended to an array in its own statement so that it is type-checked
                // separately.  In-lining the members into the container's schema, or using a closure instead
                // of a function, causes them to be type-checked together, which takes excessive time & memory
                // for shapes with many members.
                let functionName = try "make_\(shape.schemaVarName)"
                writer.write("\(declaration) \(functionName)()")
                writer.write("")
                try writer.openBlock("private func \(functionName)() -> Smithy.Schema {", "}") { writer in
                    writer.write("var members: [Smithy.Schema] = []")
                    for (index, member) in members.enumerated() {
                        try writeSchema(
                            writer: writer,
                            openWith: "members.append(Smithy.Schema(",
                            closeWith: "))",
                            shape: member,
                            containerType: shape.type,
                            index: index
                        )
                    }
                    try writeSchema(
                        writer: writer,
                        openWith: "return Smithy.Schema(",
                        shape: shape,
                        hasMembers: true
                    )
                }
            }
            // Add whitespace before the next schema
            writer.write("")
        }
        // Get rid of last trailing whitespace
        writer.unwrite("\n")
        return writer.contents
    }

    /// Writes the `Schema` initializer call for a shape.
    /// - Parameters:
    ///   - writer: The writer to be used.
    ///   - openWith: The text to open the initializer call.
    ///   - closeWith: The text to close the initializer call.
    ///   - shape: The shape to write a schema for.
    ///   - hasMembers: Whether the shape has members.  If so, their schemas must be in a variable named `members`.
    ///   - containerType: The type of the shape's container, if the shape is a member.
    ///   - index: The position of the shape in its container, if the shape is a member.
    private func writeSchema(
        writer: SwiftWriter,
        openWith: String,
        closeWith: String = ")",
        shape: Shape,
        hasMembers: Bool = false,
        containerType: ShapeType? = nil,
        index: Int? = nil
    ) throws {
        try writer.openBlock(openWith, closeWith) { writer in

            // Write the id: and type: params.  All schemas will have this
            writer.write("id: \(shape.id.rendered),")
            writer.write("type: .\(try shapeType(for: shape)),")

            // Get the TraitType-to-Node pairs for this shape's traits
            let traitPairs = try traitPairs(for: shape)

            // If there are any traits, write the traits: param
            if !traitPairs.isEmpty {
                writer.openBlock("traits: [", "],") { writer in
                    for (TraitType, node) in traitPairs {
                        // Traits are initialized using try? to convert any thrown error to nil.
                        // In practice, a trait should never throw at runtime, because every
                        // trait was already successfully constructed by the code generator
                        // while processing the model.
                        // The TraitCollection initializes from this array of optional Traits;
                        // nil elements are simply compacted out.
                        writer.write("try? Smithy.\(TraitType)(node: \(node.rendered)),")
                    }
                }
            }

            // If there are any members, write the members param
            if hasMembers {
                writer.write("members: members,")
            }

            // If this shape is a member, write the containerType: and target: param
            if let member = shape as? MemberShape {
                if let containerType {
                    writer.write("containerType: .\(containerType),")
                }
                try writer.write("target: \(member.target.schemaVarName),")
            }

            // Write the index: param if one was passed.  Only members will have an index.
            if let index {
                writer.write("index: \(index),")
            }

            // Get rid of the trailing comma since Swift 5.x will fail to compile on a
            // method param trailing comma.
            writer.unwrite(",")
        }
    }

    private func memberShapes(for shape: Shape) throws -> [MemberShape] {
        if let operationShape = shape as? OperationShape {
            // For operation shapes, synthesize members for input and output.
            let members = [
                MemberShape(id: ShapeID(id: shape.id, member: "input"), traits: [], targetID: operationShape.inputID),
                MemberShape(id: ShapeID(id: shape.id, member: "output"), traits: [], targetID: operationShape.outputID),
            ]
            members.forEach { $0.model = shape.model }
            return members
        } else if [ShapeType.enum, .intEnum].contains(shape.type) {
            // Enumerations are serialized using the raw value of their Swift type, so schemas for
            // their members are never used at runtime.  Some enumerations have over a thousand
            // members, so omitting them reduces the size & compile time of the generated schemas.
            return []
        } else {
            // For any other type of shape, just get its members from the model.
            return try (shape as? HasMembers)?.members ?? []
        }
    }

    private func shapeType(for shape: Shape) throws -> ShapeType {
        if let memberShape = shape as? MemberShape {
            return try memberShape.target.type
        }
        return shape.type
    }

    private func traitPairs(for shape: Shape) throws -> [(any Trait.Type, Node)] {
        if let memberShape = shape as? MemberShape {
            let memberTraitDict = memberShape.traits.traitDict
            let targetTraitDict = try memberShape.target.traits.traitDict

            // Get all the trait IDs that apply to this member & sort
            // Only take runtime traits, others aren't used at runtime
            let memberTraitIDs = memberTraitDict.filter { $0.value is any RuntimeTrait }.keys
            let targetTraitIDs = targetTraitDict.filter { $0.value is any RuntimeTrait }.keys
            let allTraitIDs = Array(Set(Array(memberTraitIDs) + targetTraitIDs)).smithySorted()

            // Iterate over every trait ID appearing in either the member or target
            var pairs = [(any Trait.Type, Node)]()
            for traitID in allTraitIDs {
                // Force-unwrap used here since this trait must be present in 1 of the 2 (member or target)
                let trait = memberTraitDict[traitID] ?? targetTraitDict[traitID]!

                // Call the resolvedMemberTrait method for the type of trait involved
                // If a node is resolved, add it into the pairs, along with this trait type
                let TraitType = type(of: trait)
                if let resolvedNode = try TraitType.resolvedMemberTrait(
                    member: memberTraitDict[traitID]?.node,
                    target: targetTraitDict[traitID]?.node
                ) {
                    pairs.append((TraitType, resolvedNode))
                }
            }
            return pairs
        } else {
            let traitDict = shape.traits.traitDict

            // Get the trait IDs for runtime traits & sort
            let traitIDs = Array(traitDict.filter { $0.value is any RuntimeTrait }.keys).smithySorted()
            // Map sorted IDs into tuples with their node value
            return traitIDs.map { traitID in
                let trait = traitDict[traitID]!
                let TraitType = type(of: trait)
                return (TraitType, trait.node)
            }
        }
    }
}

extension ShapeID {

    /// Change the Shape ID into a rendered ShapeID initializer call.
    var rendered: String {
        let namespaceLiteral = namespace.literal
        let nameLiteral = name.literal
        if let member {
            let memberLiteral = member.literal
            return "Smithy.ShapeID(\(namespaceLiteral), \(nameLiteral), \(memberLiteral))"
        } else {
            return "Smithy.ShapeID(\(namespaceLiteral), \(nameLiteral))"
        }
    }
}
