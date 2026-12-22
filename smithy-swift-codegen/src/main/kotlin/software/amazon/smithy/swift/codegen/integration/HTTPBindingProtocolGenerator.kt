/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */
package software.amazon.smithy.swift.codegen.integration

import software.amazon.smithy.aws.traits.auth.UnsignedPayloadTrait
import software.amazon.smithy.codegen.core.Symbol
import software.amazon.smithy.model.knowledge.TopDownIndex
import software.amazon.smithy.model.shapes.OperationShape
import software.amazon.smithy.model.shapes.Shape
import software.amazon.smithy.model.traits.HttpHeaderTrait
import software.amazon.smithy.model.traits.HttpLabelTrait
import software.amazon.smithy.model.traits.HttpPayloadTrait
import software.amazon.smithy.model.traits.HttpPrefixHeadersTrait
import software.amazon.smithy.model.traits.HttpQueryParamsTrait
import software.amazon.smithy.model.traits.HttpQueryTrait
import software.amazon.smithy.model.traits.RequiresLengthTrait
import software.amazon.smithy.swift.codegen.SwiftWriter
import software.amazon.smithy.swift.codegen.integration.middlewares.AuthSchemeMiddleware
import software.amazon.smithy.swift.codegen.integration.middlewares.ClockSkewMiddleware
import software.amazon.smithy.swift.codegen.integration.middlewares.ContentLengthMiddleware
import software.amazon.smithy.swift.codegen.integration.middlewares.ContentMD5Middleware
import software.amazon.smithy.swift.codegen.integration.middlewares.IdempotencyTokenMiddleware
import software.amazon.smithy.swift.codegen.integration.middlewares.LoggingMiddleware
import software.amazon.smithy.swift.codegen.integration.middlewares.OperationInputUrlHostMiddleware
import software.amazon.smithy.swift.codegen.integration.middlewares.RetryMiddleware
import software.amazon.smithy.swift.codegen.integration.middlewares.SignerMiddleware
import software.amazon.smithy.swift.codegen.middleware.OperationMiddlewareGenerator
import software.amazon.smithy.swift.codegen.model.findStreamingMember
import software.amazon.smithy.swift.codegen.model.hasTrait
import software.amazon.smithy.swift.codegen.swiftmodules.ClientRuntimeTypes
import software.amazon.smithy.swift.codegen.utils.SDKFileUtils
import software.amazon.smithy.utils.OptionalUtils
import java.util.Optional
import java.util.logging.Logger

/**
 * Checks to see if shape is in the body of the http request
 */
fun Shape.isInHttpBody(): Boolean {
    val hasNoHttpTraitsOutsideOfPayload =
        !this.hasTrait(HttpLabelTrait::class.java) &&
            !this.hasTrait(HttpHeaderTrait::class.java) &&
            !this.hasTrait(HttpPrefixHeadersTrait::class.java) &&
            !this.hasTrait(HttpQueryTrait::class.java) &&
            !this.hasTrait(HttpQueryParamsTrait::class.java)
    return this.hasTrait(HttpPayloadTrait::class.java) || hasNoHttpTraitsOutsideOfPayload
}

/**
 * Abstract implementation useful for all HTTP protocols
 */
abstract class HTTPBindingProtocolGenerator(
    override val customizations: HTTPProtocolCustomizable,
) : ProtocolGenerator {
    @Suppress("ktlint:standard:property-naming")
    private val LOGGER = Logger.getLogger(javaClass.name)

    open val retryErrorInfoProviderExpressionOverride: String? get() = null

    open val longPollingBackoffExpressionOverride: String? get() = null

    override var serviceErrorProtocolSymbol: Symbol = ClientRuntimeTypes.Http.HttpError

    // Checks for @requiresLength trait
    // Returns true if the operation:
    // - has a streaming member with @httpPayload trait
    // - target is a blob shape with @requiresLength trait
    private fun hasRequiresLengthTrait(
        ctx: ProtocolGenerator.GenerationContext,
        op: OperationShape,
    ): Boolean {
        if (op.input.isPresent) {
            val inputShape = ctx.model.expectShape(op.input.get())
            val streamingMember = inputShape.findStreamingMember(ctx.model)
            if (streamingMember != null) {
                val targetShape = ctx.model.expectShape(streamingMember.target)
                if (targetShape != null) {
                    return streamingMember.hasTrait<HttpPayloadTrait>() &&
                        targetShape.isBlobShape &&
                        targetShape.hasTrait<RequiresLengthTrait>()
                }
            }
        }
        return false
    }

    // Checks for @unsignedPayload trait on an operation
    private fun hasUnsignedPayloadTrait(op: OperationShape): Boolean = op.hasTrait<UnsignedPayloadTrait>()

    override fun generateProtocolClient(ctx: ProtocolGenerator.GenerationContext) {
        val symbol = ctx.symbolProvider.toSymbol(ctx.service)
        val filename = SDKFileUtils(ctx.settings).sourcesDirFilePath(symbol.name)
        ctx.delegator.useFileWriter(filename) { writer ->
            val serviceSymbol = ctx.symbolProvider.toSymbol(ctx.service)
            val clientGenerator =
                httpProtocolClientGeneratorFactory.createHttpProtocolClientGenerator(
                    ctx,
                    getProtocolHttpBindingResolver(ctx, defaultContentType),
                    writer,
                    serviceSymbol.name,
                    defaultContentType,
                    customizations,
                    operationMiddleware,
                )
            clientGenerator.render()
        }
    }

    override fun generateSmokeTests(ctx: ProtocolGenerator.GenerationContext) = customizations.smokeTestGenerator(ctx).generateSmokeTests()

    override fun initializeMiddleware(ctx: ProtocolGenerator.GenerationContext) {
        val resolver = getProtocolHttpBindingResolver(ctx, defaultContentType)
        for (operation in getHttpBindingOperations(ctx)) {
            /*
             * Note: the order of middlewares here does not reflect the order of execution in the actual client call.
             * The order here simply means the order in which middleware are added to CODEGEN middleware stack.
             */
            operationMiddleware.appendMiddleware(operation, IdempotencyTokenMiddleware(ctx.model, ctx.symbolProvider))
            operationMiddleware.appendMiddleware(operation, ContentMD5Middleware(ctx.model, ctx.symbolProvider))
            operationMiddleware.appendMiddleware(operation, OperationInputUrlHostMiddleware(ctx.model, ctx.symbolProvider, operation))
            operationMiddleware.appendMiddleware(
                operation,
                ContentLengthMiddleware(
                    ctx.model,
                    shouldRenderEncodableConformance,
                    hasRequiresLengthTrait(ctx, operation),
                    hasUnsignedPayloadTrait(operation),
                ),
            )
            operationMiddleware.appendMiddleware(operation, LoggingMiddleware(ctx.model, ctx.symbolProvider))
            operationMiddleware.appendMiddleware(
                operation,
                ClockSkewMiddleware(ctx.model, ctx.symbolProvider, clockSkewErrorClassifierSymbol),
            )
            operationMiddleware.appendMiddleware(operation, RetryMiddleware(ctx.model, ctx.symbolProvider, retryErrorInfoProviderSymbol))
            operationMiddleware.appendMiddleware(operation, SignerMiddleware(ctx.model, ctx.symbolProvider))
            addProtocolSpecificMiddleware(ctx, operation)
            addServiceSpecificMiddleware(ctx, operation)
            operationMiddleware.appendMiddleware(operation, AuthSchemeMiddleware(ctx.model, ctx.symbolProvider))
            for (integration in ctx.integrations) {
                integration.customizeMiddleware(ctx, operation, operationMiddleware)
            }
            // must be last to support adding business metrics
            addUserAgentMiddleware(ctx, operation)
        }
    }

    override val operationMiddleware = OperationMiddlewareGenerator()

    protected abstract val httpProtocolClientGeneratorFactory: HttpProtocolClientGeneratorFactory

    protected abstract val shouldRenderEncodableConformance: Boolean

    protected abstract fun addProtocolSpecificMiddleware(
        ctx: ProtocolGenerator.GenerationContext,
        operation: OperationShape,
    )

    protected open fun addServiceSpecificMiddleware(
        ctx: ProtocolGenerator.GenerationContext,
        operation: OperationShape,
    ) {
        // No operation.  Override in subclasses to install per-service custom middleware/interceptors.
    }

    protected abstract fun addUserAgentMiddleware(
        ctx: ProtocolGenerator.GenerationContext,
        operation: OperationShape,
    )

    /**
     * Get the operations with HTTP Bindings.
     *
     * @param ctx the generation context
     * @return the list of operation shapes
     */
    open fun getHttpBindingOperations(ctx: ProtocolGenerator.GenerationContext): List<OperationShape> {
        val topDownIndex: TopDownIndex = TopDownIndex.of(ctx.model)
        val containedOperations: MutableList<OperationShape> = mutableListOf()
        for (operation in topDownIndex.getContainedOperations(ctx.service)) {
            OptionalUtils.ifPresentOrElse(
                Optional.of(getProtocolHttpBindingResolver(ctx, defaultContentType).httpTrait(operation)::class.java),
                { containedOperations.add(operation) },
            ) {
                LOGGER.warning(
                    "Unable to fetch $protocolName protocol request bindings for ${operation.id} because " +
                        "it does not have an http binding trait",
                )
            }
        }
        return containedOperations
    }
}

class DefaultServiceConfig(
    writer: SwiftWriter,
    serviceName: String,
) : ServiceConfig(writer, serviceName, serviceName)
