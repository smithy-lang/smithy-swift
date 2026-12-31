//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
@_spi(SchemaBasedSerde)
import Smithy

final class TraitCollectionTests: XCTestCase {

    func test_init_createsTraitCollectionWithListOfTraits() throws {
        let subject: TraitCollection = [
            SensitiveTrait(),
            RequiredTrait(),
            DefaultTrait("abc"),
        ]

        XCTAssertEqual(subject, [DefaultTrait("abc"), SensitiveTrait(), RequiredTrait()])
    }

    func test_init_createsTraitCollectionWithShapeIDToNodeMapAndListOfTraitTypes() throws {
        let subject = try TraitCollection(traitDict: [
            SensitiveTrait.id: [:],
            RequiredTrait.id: [:],
            DefaultTrait.id: "abc",
        ], traitTypes: [
            DefaultTrait.self,
            RequiredTrait.self,
            SensitiveTrait.self,
        ])

        XCTAssertEqual(subject, [DefaultTrait("abc"), SensitiveTrait(), RequiredTrait()])
    }

    func test_adding_mergesTraits() throws {
        let original: TraitCollection = [SensitiveTrait()]
        let new: TraitCollection = [RequiredTrait()]
        let combined = original.adding(new)

        XCTAssertEqual(combined, [SensitiveTrait(), RequiredTrait()])
    }
}
