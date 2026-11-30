/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */
package software.amazon.smithy.swift.codegen.integration

import software.amazon.smithy.codegen.core.Symbol
import software.amazon.smithy.codegen.core.SymbolProvider
import software.amazon.smithy.model.Model
import software.amazon.smithy.model.shapes.OperationShape
import software.amazon.smithy.model.shapes.ServiceShape
import software.amazon.smithy.protocoltests.traits.HttpMessageTestCase
import software.amazon.smithy.swift.codegen.SwiftWriter
import software.amazon.smithy.swift.codegen.utils.isSerdeBenchmarkTest

/**
 * Abstract base implementation for protocol test generators to extend in order to generate HttpMessageTestCase
 * specific protocol tests.
 *
 * @param T Specific HttpMessageTestCase the protocol test generator is for.
 */
abstract class HttpProtocolUnitTestGenerator<T : HttpMessageTestCase>
    protected constructor(
        builder: Builder<T>,
    ) {
        protected val ctx: ProtocolGenerator.GenerationContext = builder.ctx!!
        protected val symbolProvider: SymbolProvider = builder.symbolProvider!!
        protected var model: Model = builder.model!!
        private val testCases: List<T> = builder.testCases!!
        protected val operation: OperationShape = builder.operation!!
        protected val writer: SwiftWriter = builder.writer!!
        protected val httpProtocolCustomizable = builder.httpProtocolCustomizable!!
        protected val httpBindingResolver = builder.httpBindingResolver!!
        protected val serviceName: String = builder.serviceName!!

        /**
         * The XCTest base class that the generated test class inherits from, which provides test helpers.
         *
         * Used only when [testSuiteProtocolSymbol] is `null`.
         */
        open val baseTestClassSymbol: Symbol? = null

        /**
         * The protocol that the generated Swift Testing suite conforms to, which provides test helpers.
         *
         * If `null`, an XCTest class that inherits from [baseTestClassSymbol] is rendered instead.
         */
        open val testSuiteProtocolSymbol: Symbol? = null

        private val usesSwiftTesting: Boolean
            get() = testSuiteProtocolSymbol != null

        /**
         * True if any test in this suite is a serde benchmark.
         */
        protected val hasSerdeBenchmarkTests: Boolean
            get() = testCases.any { it.isSerdeBenchmarkTest }

        /**
         * Render a Swift Testing suite, or an XCTest class, and unit tests for the specified [testCases]
         */
        fun renderTestClass(testClassName: String) {
            writer.write("")
            val testSuiteProtocolSymbol = testSuiteProtocolSymbol
            if (testSuiteProtocolSymbol == null) {
                writer.openBlock("class \$L: \$N {", "}", testClassName, baseTestClassSymbol!!) {
                    testCases.forEach { renderTestFunction(it) }
                    renderSuiteHelpers()
                }
                return
            }
            // Serde benchmarks measure performance, so the other tests in the suite should not run alongside them.
            // `.serialized` only applies within this suite; `SerdeBenchmarker` keeps benchmarks in different
            // suites from running at the same time.
            val suiteTraits = if (hasSerdeBenchmarkTests) "(.serialized)" else ""
            writer.write("@Suite\$L", suiteTraits)
            writer.openBlock(
                "struct \$L: \$N {",
                "}",
                testClassName,
                testSuiteProtocolSymbol,
            ) {
                testCases.forEach { renderTestFunction(it) }
                renderSuiteHelpers()
            }
        }

        /**
         * Render private helper methods shared by the tests in the suite, if any.
         */
        protected open fun renderSuiteHelpers() {}

        /**
         * Write a single unit test function using the given [writer]
         */
        private fun renderTestFunction(test: T) {
            writer.write("")
            test.documentation.ifPresent {
                writer.writeDocs(it)
            }
            if (usesSwiftTesting) writer.write("@Test")
            writer.openBlock("func test_${test.id}() async throws {", "}") {
                renderTestBody(test)
            }
        }

        /**
         * Render the body of a unit test
         */
        protected abstract fun renderTestBody(test: T)

        abstract class Builder<T : HttpMessageTestCase> {
            var ctx: ProtocolGenerator.GenerationContext? = null
            var symbolProvider: SymbolProvider? = null
            var model: Model? = null
            var testCases: List<T>? = null
            var service: ServiceShape? = null
            var operation: OperationShape? = null
            var writer: SwiftWriter? = null
            var serviceName: String? = null
            var httpProtocolCustomizable: HTTPProtocolCustomizable? = null
            var httpBindingResolver: HttpBindingResolver? = null

            fun symbolProvider(provider: SymbolProvider): Builder<T> = apply { this.symbolProvider = provider }

            fun model(model: Model): Builder<T> = apply { this.model = model }

            fun testCases(testCases: List<T>): Builder<T> = apply { this.testCases = testCases }

            fun ctx(ctx: ProtocolGenerator.GenerationContext): Builder<T> = apply { this.ctx = ctx }

            fun operation(operation: OperationShape): Builder<T> = apply { this.operation = operation }

            fun writer(writer: SwiftWriter): Builder<T> = apply { this.writer = writer }

            fun serviceName(serviceName: String): Builder<T> = apply { this.serviceName = serviceName }

            fun httpProtocolCustomizable(httpProtocolCustomizable: HTTPProtocolCustomizable): Builder<T> =
                apply {
                    this.httpProtocolCustomizable =
                        httpProtocolCustomizable
                }

            fun httpBindingResolver(httpBindingResolver: HttpBindingResolver): Builder<T> =
                apply {
                    this.httpBindingResolver =
                        httpBindingResolver
                }

            abstract fun build(): HttpProtocolUnitTestGenerator<T>
        }
    }
