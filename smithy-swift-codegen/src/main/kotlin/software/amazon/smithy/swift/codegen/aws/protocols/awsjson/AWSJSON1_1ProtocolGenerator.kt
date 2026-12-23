/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */

package software.amazon.smithy.swift.codegen.aws.protocols.awsjson

import software.amazon.smithy.aws.traits.protocols.AwsJson1_1Trait
import software.amazon.smithy.codegen.core.Symbol
import software.amazon.smithy.model.shapes.MemberShape
import software.amazon.smithy.model.shapes.OperationShape
import software.amazon.smithy.model.shapes.Shape
import software.amazon.smithy.model.shapes.ShapeId
import software.amazon.smithy.swift.codegen.integration.DefaultHTTPProtocolCustomizations
import software.amazon.smithy.swift.codegen.integration.HttpBindingResolver
import software.amazon.smithy.swift.codegen.integration.ProtocolGenerator
import software.amazon.smithy.swift.codegen.integration.isEventStreaming
import software.amazon.smithy.swift.codegen.integration.middlewares.ContentTypeMiddleware
import software.amazon.smithy.swift.codegen.integration.middlewares.MutateHeadersMiddleware
import software.amazon.smithy.swift.codegen.middleware.MiddlewareRenderable
import software.amazon.smithy.swift.codegen.model.targetOrSelf
import software.amazon.smithy.swift.codegen.protocols.core.SmithyHTTPBindingProtocolGenerator

@Suppress("ktlint:standard:class-naming")
open class AWSJSON1_1ProtocolGenerator(
    customizations: DefaultHTTPProtocolCustomizations = AWSJSONCustomizations("1_1"),
    operationEndpointResolverMiddlewareFactory: ((ProtocolGenerator.GenerationContext, Symbol) -> MiddlewareRenderable)? = null,
    userAgentMiddlewareFactory: ((ProtocolGenerator.GenerationContext) -> MiddlewareRenderable)? = null,
    private val xAmzTargetMiddlewareFactory: ((ProtocolGenerator.GenerationContext) -> MiddlewareRenderable)? = null,
    serviceErrorProtocolSymbolOverride: Symbol? = null,
    clockSkewErrorClassifierSymbolOverride: Symbol? = null,
    retryErrorInfoProviderSymbolOverride: Symbol? = null,
) : SmithyHTTPBindingProtocolGenerator(
        customizations,
        operationEndpointResolverMiddlewareFactory,
        userAgentMiddlewareFactory,
        serviceErrorProtocolSymbolOverride,
        clockSkewErrorClassifierSymbolOverride,
        retryErrorInfoProviderSymbolOverride,
    ) {
    override val defaultContentType = "application/x-amz-json-1.1"
    override val protocol: ShapeId = AwsJson1_1Trait.ID
    override val shouldRenderEncodableConformance: Boolean = true
    override val protocolTestsToIgnore =
        setOf(
            "SDKAppliedContentEncoding_awsJson1_1",
            "SDKAppendsGzipAndIgnoresHttpProvidedEncoding_awsJson1_1",
        )

    override fun getProtocolHttpBindingResolver(
        ctx: ProtocolGenerator.GenerationContext,
        defaultContentType: String,
    ): HttpBindingResolver = AWSJSONHttpBindingResolver(ctx, defaultContentType)

    override fun addProtocolSpecificMiddleware(
        ctx: ProtocolGenerator.GenerationContext,
        operation: OperationShape,
    ) {
        super.addProtocolSpecificMiddleware(ctx, operation)

        val xAmzTargetValue = "${ctx.service.id.name}.${operation.id.name}"
        val xAmzTargetMiddleware =
            xAmzTargetMiddlewareFactory?.invoke(ctx)
                ?: MutateHeadersMiddleware(overrideHeaders = mapOf("X-Amz-Target" to xAmzTargetValue))
        operationMiddleware.appendMiddleware(operation, xAmzTargetMiddleware)

        // Remove these middlewares, they are handled by applying the ClientProtocol & Operation
        // to the orchestrator
        operationMiddleware.removeMiddleware(operation, "OperationInputBodyMiddleware")
        operationMiddleware.removeMiddleware(operation, "DeserializeMiddleware")

        // Remove this middleware as it will be handled by a plugin
        operationMiddleware.removeMiddleware(operation, "OperationInputUrlPathMiddleware")
        operationMiddleware.removeMiddleware(operation, "OperationInputQueryItemMiddleware")
        operationMiddleware.removeMiddleware(operation, "OperationInputHeadersMiddleware")

        val resolver = getProtocolHttpBindingResolver(ctx, defaultContentType)
        operationMiddleware.removeMiddleware(operation, "ContentTypeMiddleware")
        operationMiddleware.appendMiddleware(
            operation,
            ContentTypeMiddleware(ctx.model, ctx.symbolProvider, resolver.determineRequestContentType(operation), true),
        )
    }

    override fun httpBodyMembers(
        ctx: ProtocolGenerator.GenerationContext,
        shape: Shape,
    ): List<MemberShape> =
        shape
            .members()
            .filter { !it.targetOrSelf(ctx.model).isEventStreaming }
            .toList()
}
