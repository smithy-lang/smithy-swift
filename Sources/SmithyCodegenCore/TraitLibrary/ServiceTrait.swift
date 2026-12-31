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
import struct Smithy.TraitError
@_spi(SchemaBasedSerde)
import var Smithy.traitUniqueIndexCounter

/// https://smithy.io/2.0/aws/aws-core.html#aws-api-service-trait
@_spi(SchemaBasedSerde)
public final class ServiceTrait: Trait {
    public static var id: ShapeID { .init("aws.api", "service") }

    public static let uniqueIndex = traitUniqueIndexCounter.getNextIndex()

    public let node: Node
    public let sdkId: String

    public init(node: Node) throws {
        guard case .object(let object) = node else {
            throw TraitError("ServiceTrait does not have root object")
        }
        guard let sdkId = object["sdkId"]?.string else {
            throw TraitError("ServiceTrait does not have sdkId")
        }
        self.node = node
        self.sdkId = sdkId
    }
}
