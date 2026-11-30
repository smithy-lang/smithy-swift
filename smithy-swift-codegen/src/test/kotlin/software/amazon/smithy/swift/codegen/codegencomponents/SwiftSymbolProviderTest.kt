package software.amazon.smithy.swift.codegen.codegencomponents

/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import software.amazon.smithy.model.shapes.ShapeId
import software.amazon.smithy.swift.codegen.SwiftCodegenPlugin
import software.amazon.smithy.swift.codegen.SwiftWriter
import software.amazon.smithy.swift.codegen.asSmithyModel
import software.amazon.smithy.swift.codegen.defaultSettings
import software.amazon.smithy.swift.codegen.model.defaultValue
import software.amazon.smithy.swift.codegen.model.defaultValueFromClosure
import software.amazon.smithy.swift.codegen.utils.clientName

class SwiftSymbolProviderTest {
    // See https://smithy.io/2.0/aws/aws-core.html#using-sdk-service-id-for-client-naming
    @Test
    fun `it produces the correct string transformation for client names`() {
        assertEquals("APIGateway", "API Gateway".clientName())
        assertEquals("Lambda", "Lambda".clientName())
        assertEquals("ElastiCache", "ElastiCache".clientName())
        assertEquals("ApiGatewayManagementApi", "ApiGatewayManagementApi".clientName())
        assertEquals("MigrationHubConfig", "MigrationHub Config".clientName())
        assertEquals("IoTFleetHub", "IoTFleetHub".clientName())
        assertEquals("IoT1ClickProjects", "IoT 1Click Projects".clientName())
        assertEquals("DynamoDB", "DynamoDB".clientName())
        assertEquals("ExampleClient", "Example Client".clientName())
        assertEquals("ExampleClient", " Example Client ".clientName())
        assertEquals("EMRServerless", "EMR Serverless".clientName())
    }

    private val bigNumberModel =
        """
        ${'$'}version: "2.0"

        namespace com.test

        use aws.protocols#restJson1

        @restJson1
        service Example {
            version: "1.0"
            operations: []
        }

        bigInteger CustomBigInteger

        structure Numbers {
            bigInteger: BigInteger
            bigDecimal: BigDecimal
            custom: CustomBigInteger
            @default(0)
            zeroInteger: BigInteger
            @default(1.50)
            decimalWithDefault: BigDecimal
            @default(123456789012345678901234567890)
            largeInteger: BigInteger
        }
        """.trimIndent().asSmithyModel()

    private fun symbolFor(member: String) =
        SwiftCodegenPlugin
            .createSymbolProvider(bigNumberModel, bigNumberModel.defaultSettings())
            .toSymbol(bigNumberModel.expectShape(ShapeId.from("com.test#Numbers\$$member")))

    @Test
    fun `it maps bigInteger and bigDecimal to arbitrary-precision types`() {
        assertEquals("Smithy.BigInteger", symbolFor("bigInteger").fullName)
        assertEquals("Smithy.BigDecimal", symbolFor("bigDecimal").fullName)
        assertEquals("Smithy.BigInteger", symbolFor("custom").fullName)
    }

    @Test
    fun `it declares the arbitrary-precision types as structs so they are imported as structs`() {
        assertEquals("struct", symbolFor("bigInteger").getProperty("decl").get())
        assertEquals("struct", symbolFor("bigDecimal").getProperty("decl").get())
    }

    @Test
    fun `it renders bigInteger and bigDecimal defaults as constructor calls`() {
        val writer = SwiftWriter("test", moduleName = "TestModule")
        assertEquals(
            "try! Smithy.BigInteger(\"0\")",
            symbolFor("zeroInteger").defaultValueFromClosure(writer),
        )
        assertEquals(
            "try! Smithy.BigDecimal(\"1.5\")",
            symbolFor("decimalWithDefault").defaultValueFromClosure(writer),
        )
        assertEquals(
            "try! Smithy.BigInteger(\"123456789012345678901234567890\")",
            symbolFor("largeInteger").defaultValueFromClosure(writer),
        )
    }
}
