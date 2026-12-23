/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */

package software.amazon.smithy.swift.codegen.aws.protocols.awsquery

import software.amazon.smithy.aws.traits.protocols.AwsQueryTrait
import software.amazon.smithy.codegen.core.Symbol
import software.amazon.smithy.model.shapes.MemberShape
import software.amazon.smithy.model.shapes.OperationShape
import software.amazon.smithy.model.shapes.Shape
import software.amazon.smithy.model.shapes.ShapeId
import software.amazon.smithy.swift.codegen.aws.protocols.formurl.FormURLHttpBindingResolver
import software.amazon.smithy.swift.codegen.integration.DefaultHTTPProtocolCustomizations
import software.amazon.smithy.swift.codegen.integration.HttpBindingResolver
import software.amazon.smithy.swift.codegen.integration.ProtocolGenerator
import software.amazon.smithy.swift.codegen.integration.middlewares.ContentTypeMiddleware
import software.amazon.smithy.swift.codegen.integration.middlewares.OperationInputBodyMiddleware
import software.amazon.smithy.swift.codegen.integration.serde.SerdeUtils
import software.amazon.smithy.swift.codegen.middleware.MiddlewareRenderable
import software.amazon.smithy.swift.codegen.protocols.core.SmithyHTTPBindingProtocolGenerator

open class AWSQueryProtocolGenerator(
    customizations: DefaultHTTPProtocolCustomizations = AWSQueryCustomizations(),
    operationEndpointResolverMiddlewareFactory: ((ProtocolGenerator.GenerationContext, Symbol) -> MiddlewareRenderable)? = null,
    userAgentMiddlewareFactory: ((ProtocolGenerator.GenerationContext) -> MiddlewareRenderable)? = null,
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
    override val defaultContentType = "application/x-www-form-urlencoded"
    override val protocol: ShapeId = AwsQueryTrait.ID

    override fun getProtocolHttpBindingResolver(
        ctx: ProtocolGenerator.GenerationContext,
        defaultContentType: String,
    ): HttpBindingResolver = FormURLHttpBindingResolver(ctx, defaultContentType)

    override val shouldRenderEncodableConformance = true
    override val protocolTestsToIgnore =
        setOf(
            "SDKAppliedContentEncoding_awsQuery",
            "SDKAppendsGzipAndIgnoresHttpProvidedEncoding_awsQuery",
        )

    override fun addProtocolSpecificMiddleware(
        ctx: ProtocolGenerator.GenerationContext,
        operation: OperationShape,
    ) {
        super.addProtocolSpecificMiddleware(ctx, operation)
        operationMiddleware.removeMiddleware(operation, "OperationInputBodyMiddleware")
        if (SerdeUtils.useSchemaBased(ctx)) {
            // Remove these middlewares, they are handled by applying the ClientProtocol & Operation
            // to the orchestrator
            operationMiddleware.removeMiddleware(operation, "DeserializeMiddleware")

            // Remove these middlewares; the client protocol sets the path, and awsQuery binds no members
            // to the query string or headers
            operationMiddleware.removeMiddleware(operation, "OperationInputUrlPathMiddleware")
            operationMiddleware.removeMiddleware(operation, "OperationInputQueryItemMiddleware")
            operationMiddleware.removeMiddleware(operation, "OperationInputHeadersMiddleware")
        } else {
            operationMiddleware.appendMiddleware(operation, OperationInputBodyMiddleware(ctx, true))
        }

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
    ): List<MemberShape> = shape.members().toList()
}
