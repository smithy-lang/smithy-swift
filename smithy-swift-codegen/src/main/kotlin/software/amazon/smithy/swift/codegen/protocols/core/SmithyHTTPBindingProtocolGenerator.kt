/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */
package software.amazon.smithy.swift.codegen.protocols.core

import software.amazon.smithy.codegen.core.Symbol
import software.amazon.smithy.model.shapes.OperationShape
import software.amazon.smithy.rulesengine.traits.EndpointTestsTrait
import software.amazon.smithy.swift.codegen.EndpointTestGenerator
import software.amazon.smithy.swift.codegen.integration.HTTPBindingProtocolGenerator
import software.amazon.smithy.swift.codegen.integration.HTTPProtocolCustomizable
import software.amazon.smithy.swift.codegen.integration.HttpProtocolTestGenerator
import software.amazon.smithy.swift.codegen.integration.HttpProtocolUnitTestErrorGenerator
import software.amazon.smithy.swift.codegen.integration.HttpProtocolUnitTestRequestGenerator
import software.amazon.smithy.swift.codegen.integration.HttpProtocolUnitTestResponseGenerator
import software.amazon.smithy.swift.codegen.integration.ProtocolGenerator
import software.amazon.smithy.swift.codegen.integration.SmithyHttpProtocolClientGeneratorFactory
import software.amazon.smithy.swift.codegen.integration.middlewares.OperationEndpointResolverMiddleware
import software.amazon.smithy.swift.codegen.middleware.MiddlewareRenderable
import software.amazon.smithy.swift.codegen.model.endpointParameters
import software.amazon.smithy.swift.codegen.model.getTrait
import software.amazon.smithy.swift.codegen.utils.SDKFileUtils

abstract class SmithyHTTPBindingProtocolGenerator(
    customizations: HTTPProtocolCustomizable,
    private val operationEndpointResolverMiddlewareFactory: ((ProtocolGenerator.GenerationContext, Symbol) -> MiddlewareRenderable)? = null,
    private val userAgentMiddlewareFactory: ((ProtocolGenerator.GenerationContext) -> MiddlewareRenderable)? = null,
    serviceErrorProtocolSymbolOverride: Symbol? = null,
    clockSkewErrorClassifierSymbolOverride: Symbol? = null,
    retryErrorInfoProviderSymbolOverride: Symbol? = null,
) : HTTPBindingProtocolGenerator(customizations) {
    override val httpProtocolClientGeneratorFactory = SmithyHttpProtocolClientGeneratorFactory()

    init {
        serviceErrorProtocolSymbolOverride?.let { serviceErrorProtocolSymbol = it }
    }

    override val clockSkewErrorClassifierSymbol: Symbol =
        clockSkewErrorClassifierSymbolOverride ?: ProtocolGenerator.DefaultClockSkewErrorClassifierSymbol

    override val retryErrorInfoProviderSymbol: Symbol =
        retryErrorInfoProviderSymbolOverride ?: ProtocolGenerator.DefaultRetryErrorInfoProviderSymbol

    val requestTestBuilder = HttpProtocolUnitTestRequestGenerator.Builder()
    val responseTestBuilder = HttpProtocolUnitTestResponseGenerator.Builder()
    val errorTestBuilder = HttpProtocolUnitTestErrorGenerator.Builder()
    open val protocolTestsToIgnore: Set<String> = setOf()
    open val protocolTestTagsToIgnore: Set<String> = setOf()

    override val shouldRenderEncodableConformance = false

    override fun generateProtocolUnitTests(ctx: ProtocolGenerator.GenerationContext): Int =
        HttpProtocolTestGenerator(
            ctx,
            requestTestBuilder,
            responseTestBuilder,
            errorTestBuilder,
            customizations,
            getProtocolHttpBindingResolver(ctx, defaultContentType),
            protocolTestsToIgnore,
            protocolTestTagsToIgnore,
        ).generateProtocolTests() + renderEndpointsTests(ctx)

    fun renderEndpointsTests(ctx: ProtocolGenerator.GenerationContext): Int {
        var testCount = 0

        ctx.service.getTrait<EndpointTestsTrait>()?.let { testsTrait ->
            if (testsTrait.testCases?.isEmpty() == true) {
                return 0
            }

            val filename = SDKFileUtils(ctx.settings).testsDirFilePath("EndpointResolverTest")
            ctx.delegator.useFileWriter(filename) { swiftWriter ->
                testCount = +EndpointTestGenerator(testsTrait, ctx.service.endpointParameters(), ctx).render(swiftWriter)
            }
        }

        return testCount
    }

    override fun addProtocolSpecificMiddleware(
        ctx: ProtocolGenerator.GenerationContext,
        operation: OperationShape,
    ) {
        val operationEndpointResolverMiddleware =
            (
                operationEndpointResolverMiddlewareFactory
                    ?: { _, endpointMiddlewareSymbol -> OperationEndpointResolverMiddleware(ctx, endpointMiddlewareSymbol) }
            )(ctx, customizations.endpointMiddlewareSymbol)

        operationMiddleware.appendMiddleware(
            operation,
            operationEndpointResolverMiddleware,
        )
    }

    override fun addUserAgentMiddleware(
        ctx: ProtocolGenerator.GenerationContext,
        operation: OperationShape,
    ) {
        userAgentMiddlewareFactory?.let { factory ->
            val userAgentMiddleware = factory(ctx)
            operationMiddleware.appendMiddleware(operation, userAgentMiddleware)
        }
    }
}
