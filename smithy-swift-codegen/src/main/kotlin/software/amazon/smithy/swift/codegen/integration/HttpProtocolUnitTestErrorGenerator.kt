/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */
package software.amazon.smithy.swift.codegen.integration

import software.amazon.smithy.codegen.core.CodegenException
import software.amazon.smithy.model.shapes.Shape
import software.amazon.smithy.protocoltests.traits.HttpResponseTestCase
import software.amazon.smithy.swift.codegen.SwiftDependency
import software.amazon.smithy.swift.codegen.model.toLowerCamelCase
import software.amazon.smithy.swift.codegen.swiftmodules.SmithyHTTPAPITypes
import software.amazon.smithy.swift.codegen.utils.toLowerCamelCase

open class HttpProtocolUnitTestErrorGenerator protected constructor(
    builder: Builder,
) : HttpProtocolUnitTestResponseGenerator(builder) {
    val error: Shape = builder.error ?: throw CodegenException("builder did not set an error shape")

    override fun renderTestBody(test: HttpResponseTestCase) {
        renderBuildHttpResponse(test)
        writer.write("")
        renderActualOutput(test)
        writer.write("")
        renderCompareActualAndExpectedErrors(test, error)
    }

    override fun captureResponse(test: HttpResponseTestCase) {
        writer.write(
            "let actual = try await captureError(\$L.self) { try await client.\$L(input: input) }",
            symbolProvider.toSymbol(error).name,
            operation.toLowerCamelCase(),
        )
    }

    private fun renderCompareActualAndExpectedErrors(
        test: HttpResponseTestCase,
        errorShape: Shape,
    ) {
        renderExpectedOutput(test, errorShape)
        renderAssertions(test, errorShape)
    }

    override fun renderAssertions(
        test: HttpResponseTestCase,
        outputShape: Shape,
    ) {
        writer.addImport(SwiftDependency.SMITHY_HTTP_API.target)
        writer.write(
            "#expect(actual.httpResponse.statusCode == \$N(rawValue: \$L))",
            SmithyHTTPAPITypes.HTTPStatusCode,
            test.code,
        )
        super.renderAssertions(test, outputShape)
    }

    override fun renderExpectedBody(test: HttpResponseTestCase) {
        if (test.body.isPresent && test.body.get().isNotBlank()) {
            val data = bodyDataLiteral(test.body.get(), isCbor(test))
            writer.write("content: .data(\$L)", data)
        } else {
            writer.write("content: nil")
        }
    }

    class Builder : HttpProtocolUnitTestResponseGenerator.Builder() {
        var error: Shape? = null

        /**
         * Set the error shape to generate the test for
         */
        fun error(shape: Shape) = apply { error = shape }

        override fun build(): HttpProtocolUnitTestGenerator<HttpResponseTestCase> = HttpProtocolUnitTestErrorGenerator(this)
    }
}
