/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */

package software.amazon.smithy.swift.codegen.protocols.rpcv2json

import software.amazon.smithy.codegen.core.Symbol
import software.amazon.smithy.model.shapes.MemberShape
import software.amazon.smithy.model.shapes.OperationShape
import software.amazon.smithy.model.shapes.Shape
import software.amazon.smithy.model.shapes.ShapeId
import software.amazon.smithy.model.traits.UnitTypeTrait
import software.amazon.smithy.protocol.traits.Rpcv2JsonTrait
import software.amazon.smithy.swift.codegen.SyntheticClone
import software.amazon.smithy.swift.codegen.integration.DefaultHTTPProtocolCustomizations
import software.amazon.smithy.swift.codegen.integration.HttpBindingResolver
import software.amazon.smithy.swift.codegen.integration.ProtocolGenerator
import software.amazon.smithy.swift.codegen.integration.middlewares.ContentLengthMiddleware
import software.amazon.smithy.swift.codegen.integration.middlewares.ContentTypeMiddleware
import software.amazon.smithy.swift.codegen.integration.middlewares.MutateHeadersMiddleware
import software.amazon.smithy.swift.codegen.middleware.MiddlewareRenderable
import software.amazon.smithy.swift.codegen.model.getTrait
import software.amazon.smithy.swift.codegen.model.isInputEventStream
import software.amazon.smithy.swift.codegen.model.isOutputEventStream
import software.amazon.smithy.swift.codegen.model.targetOrSelf
import software.amazon.smithy.swift.codegen.protocols.core.SmithyHTTPBindingProtocolGenerator
import software.amazon.smithy.swift.codegen.protocols.rpcv2cbor.RPCV2CBORHttpBindingResolver

/**
 * Generates clients for the `smithy.protocols#rpcv2Json` protocol.
 *
 * See https://smithy.io/2.0/additional-specs/protocols/smithy-rpc-v2-json.html
 */
open class RpcV2JsonProtocolGenerator(
    customizations: DefaultHTTPProtocolCustomizations = RpcV2JsonCustomizations(),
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
    override val defaultContentType = "application/json"
    override val protocol: ShapeId = Rpcv2JsonTrait.ID
    override val shouldRenderEncodableConformance = true
    override val protocolTestsToIgnore =
        setOf(
            // Request compression is not supported by any protocol yet.
            "RpcV2JsonRequestCompressionGzip",
            // The client fills in top-level input defaults, which RpcV2JsonRequestClientPopulatesDefaultValuesInInput
            // requires and these tests forbid.
            "RpcV2JsonDefaultScalarsOmitsDefaults",
            "RpcV2JsonDefaultCollectionsOmitsEmptyDefaults",
            // The discriminated trait is optional for rpcv2Json and is not supported.
            "RpcV2JsonRequestDiscriminatedUnion",
            "RpcV2JsonRequestDiscriminatedUnionMultipleMembers",
            "RpcV2JsonRequestDiscriminatedUnionDefaultDiscriminator",
            "RpcV2JsonRequestNestedDiscriminatedUnion",
            "RpcV2JsonRequestDiscriminatedUnionDiscriminatorLast",
            "RpcV2JsonRequestNestedDiscriminatedUnionDiscriminatorsLast",
            "RpcV2JsonRequestDiscriminatedUnionList",
            "RpcV2JsonRequestStandardUnionInDiscriminatedUnion",
            "RpcV2JsonResponseDiscriminatedUnion",
            "RpcV2JsonResponseDiscriminatedUnionDiscriminatorLast",
            "RpcV2JsonResponseDiscriminatedUnionDiscriminatorInMiddle",
            "RpcV2JsonResponseDiscriminatedUnionDefaultDiscriminator",
            "RpcV2JsonResponseNestedDiscriminatedUnionDiscriminatorsLast",
            "RpcV2JsonResponseDiscriminatedUnionIgnoresUnknownFields",
            "RpcV2JsonResponseDiscriminatedUnionList",
            "RpcV2JsonResponseStandardUnionInDiscriminatedUnion",
        )

    // The RPCv2 path and method are the same for every payload format.
    override fun getProtocolHttpBindingResolver(
        ctx: ProtocolGenerator.GenerationContext,
        defaultContentType: String,
    ): HttpBindingResolver = RPCV2CBORHttpBindingResolver(ctx, defaultContentType)

    override fun addProtocolSpecificMiddleware(
        ctx: ProtocolGenerator.GenerationContext,
        operation: OperationShape,
    ) {
        super.addProtocolSpecificMiddleware(ctx, operation)

        // Remove these middlewares, they are handled by applying the ClientProtocol & Operation
        // to the orchestrator
        operationMiddleware.removeMiddleware(operation, "OperationInputBodyMiddleware")
        operationMiddleware.removeMiddleware(operation, "DeserializeMiddleware")

        // The ClientProtocol sets the path, and HTTP bindings are ignored in rpcv2Json
        operationMiddleware.removeMiddleware(operation, "OperationInputUrlPathMiddleware")
        operationMiddleware.removeMiddleware(operation, "OperationInputQueryItemMiddleware")
        operationMiddleware.removeMiddleware(operation, "OperationInputHeadersMiddleware")

        // The @streaming trait is on the union targeted by an input or output member, not on the structure itself.
        val hasEventStreamRequest = operation.isInputEventStream(ctx.model)
        val hasEventStreamResponse = operation.isOutputEventStream(ctx.model)

        val contentTypeValue = if (hasEventStreamRequest) "application/vnd.amazon.eventstream" else defaultContentType
        val acceptHeaderValue = if (hasEventStreamResponse) "application/vnd.amazon.eventstream" else defaultContentType

        // Every request for the rpcv2Json protocol MUST contain a smithy-protocol header with the value of rpc-v2-json
        val smithyProtocolRequestHeaderMiddleware =
            MutateHeadersMiddleware(
                overrideHeaders =
                    mapOf(
                        "smithy-protocol" to "rpc-v2-json",
                        "Accept" to acceptHeaderValue,
                    ),
            )

        operationMiddleware.appendMiddleware(operation, smithyProtocolRequestHeaderMiddleware)
        operationMiddleware.appendMiddleware(operation, RpcV2JsonValidateHeaderMiddleware())

        // An operation whose input targets smithy.api#Unit sends no body, so no Content-Type.
        operationMiddleware.removeMiddleware(operation, "ContentTypeMiddleware")
        if (operation.hasHttpBody(ctx)) {
            operationMiddleware.appendMiddleware(
                operation,
                ContentTypeMiddleware(ctx.model, ctx.symbolProvider, contentTypeValue, true),
            )
        }

        // An event streaming request must not set Content-Length.
        if (!hasEventStreamRequest) {
            operationMiddleware.appendMiddleware(operation, ContentLengthMiddleware(ctx.model, true, false, false))
        }
    }

    override fun httpBodyMembers(
        ctx: ProtocolGenerator.GenerationContext,
        shape: Shape,
    ): List<MemberShape> =
        shape
            .members()
            .toList()

    /**
     * @return whether the operation input does _not_ target the unit shape ([UnitTypeTrait.UNIT])
     */
    private fun OperationShape.hasHttpBody(ctx: ProtocolGenerator.GenerationContext): Boolean {
        val input =
            ctx.model.expectShape(inputShape).targetOrSelf(ctx.model).let {
                // If the input has been synthetically cloned from the original (most likely),
                // pull the archetype and check _that_
                it.getTrait<SyntheticClone>()?.let { clone ->
                    ctx.model.expectShape(clone.archetype).targetOrSelf(ctx.model)
                } ?: it
            }

        return input.id != UnitTypeTrait.UNIT
    }
}
