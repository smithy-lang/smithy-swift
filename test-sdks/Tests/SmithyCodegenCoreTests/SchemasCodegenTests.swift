//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

@_spi(SchemaBasedSerde) @testable import SmithyCodegenCore
import XCTest

final class SchemasCodegenTests: XCTestCase {

    // Enumerations are serialized by raw value, so their member schemas would never be used.
    // Covers enums, intEnums, and the Smithy 1.0 strings with the enum trait that are converted to enums.
    func test_generate_rendersEnumerationsWithoutMembers() throws {
        let schemas = try Self.generateSchemas()

        for (name, type) in [("Color", "enum"), ("Level", "intEnum"), ("LegacyColor", "enum")] {
            XCTAssertTrue(schemas.contains("""
                let schema__test__\(name): Smithy.Schema = Smithy.Schema(
                    id: Smithy.ShapeID("test", "\(name)"),
                    type: .\(type)
                )
                """), "\(name) should be rendered with no members")
            XCTAssertFalse(schemas.contains("member__test__\(name)__"), "\(name) should have no member schemas")
        }
        XCTAssertFalse(schemas.contains("EnumValueTrait"))
    }

    // Members of other shapes are used at runtime, including those that target an enumeration.
    func test_generate_rendersMembersThatTargetEnumerations() throws {
        let schemas = try Self.generateSchemas()

        for (index, (member, type, target)) in [
            ("color", "enum", "Color"), ("legacyColor", "enum", "LegacyColor"), ("level", "intEnum", "Level"),
        ].enumerated() {
            XCTAssertTrue(schemas.contains("""
                private let member__test__Paint__\(member): Smithy.Schema = Smithy.Schema(
                    id: Smithy.ShapeID("test", "Paint", "\(member)"),
                    type: .\(type),
                """), "Paint should have a member schema for \(member)")
            XCTAssertTrue(schemas.contains("""
                    target: schema__test__\(target),
                    index: \(index)
                )
                """), "\(member) should target \(target)")
        }
    }

    private static func generateSchemas() throws -> String {
        let settings = try JSONDecoder().decode(SwiftSettings.self, from: Data(#"{ "service": "test#Service" }"#.utf8))
        let astModel = try JSONDecoder().decode(ASTModel.self, from: Data(modelJSON.utf8))
        let ctx = try GenerationContext(settings: settings, model: Model(astModel: astModel))
        return try SchemasCodegen().generate(ctx: ctx)
    }

    private static let modelJSON = """
        {
            "smithy": "2.0",
            "shapes": {
                "test#Service": {
                    "type": "service",
                    "version": "2026-12-31",
                    "operations": [{ "target": "test#GetPaint" }]
                },
                "test#GetPaint": {
                    "type": "operation",
                    "input": { "target": "smithy.api#Unit" },
                    "output": { "target": "test#GetPaintOutput" }
                },
                "test#GetPaintOutput": {
                    "type": "structure",
                    "members": { "paint": { "target": "test#Paint" } }
                },
                "test#Paint": {
                    "type": "structure",
                    "members": {
                        "color": { "target": "test#Color" },
                        "legacyColor": { "target": "test#LegacyColor" },
                        "level": { "target": "test#Level" }
                    }
                },
                "test#Color": {
                    "type": "enum",
                    "members": {
                        "RED": { "target": "smithy.api#Unit", "traits": { "smithy.api#enumValue": "red" } },
                        "BLUE": { "target": "smithy.api#Unit", "traits": { "smithy.api#enumValue": "blue" } }
                    }
                },
                "test#Level": {
                    "type": "intEnum",
                    "members": {
                        "LOW": { "target": "smithy.api#Unit", "traits": { "smithy.api#enumValue": 1 } },
                        "HIGH": { "target": "smithy.api#Unit", "traits": { "smithy.api#enumValue": 2 } }
                    }
                },
                "test#LegacyColor": {
                    "type": "string",
                    "traits": {
                        "smithy.api#enum": [{ "value": "red", "name": "RED" }, { "value": "blue", "name": "BLUE" }]
                    }
                }
            }
        }
        """
}
