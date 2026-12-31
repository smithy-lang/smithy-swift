//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import enum Smithy.Node
@_spi(SchemaBasedSerde)
import struct Smithy.ShapeID
@_spi(SchemaBasedSerde)
import protocol Smithy.Trait
@_spi(SchemaBasedSerde)
import var Smithy.traitUniqueIndexCounter

/// https://smithy.io/2.0/spec/type-refinement-traits.html#enumvalue-trait
@_spi(SchemaBasedSerde)
public final class EnumValueTrait: Trait {
    public static var id: ShapeID { .init("smithy.api", "enumValue") }

    public static let uniqueIndex = traitUniqueIndexCounter.getNextIndex()

    public let node: Node

    public init(node: Node) throws {
        self.node = node
    }

    public init(value: String) {
        self.node = .string(value)
    }

    public init(value: Int) {
        self.node = .number(Double(value))
    }
}
