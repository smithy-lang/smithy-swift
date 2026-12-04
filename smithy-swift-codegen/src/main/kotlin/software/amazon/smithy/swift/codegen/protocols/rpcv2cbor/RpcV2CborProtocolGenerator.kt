package software.amazon.smithy.swift.codegen.protocols.rpcv2cbor

import software.amazon.smithy.codegen.core.Symbol
import software.amazon.smithy.model.shapes.MemberShape
import software.amazon.smithy.model.shapes.OperationShape
import software.amazon.smithy.model.shapes.Shape
import software.amazon.smithy.model.shapes.ShapeId
import software.amazon.smithy.model.traits.UnitTypeTrait
import software.amazon.smithy.protocol.traits.Rpcv2CborTrait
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

open class RpcV2CborProtocolGenerator(
    customizations: DefaultHTTPProtocolCustomizations = RpcV2CborCustomizations(),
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
    override val defaultContentType = "application/cbor"
    override val protocol: ShapeId = Rpcv2CborTrait.ID
    override val shouldRenderEncodableConformance = true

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

        // Remove this middleware as it will be handled by a RPCv2CBOR plugin
        operationMiddleware.removeMiddleware(operation, "OperationInputUrlPathMiddleware")
        operationMiddleware.removeMiddleware(operation, "OperationInputQueryItemMiddleware")

        // Remove the header middleware if installed, modeled HTTP headers are not supported in RPCv2CBOR
        operationMiddleware.removeMiddleware(operation, "OperationInputHeadersMiddleware")

        // The @streaming trait is on the union targeted by an input or output member, not on the structure itself.
        val hasEventStreamRequest = operation.isInputEventStream(ctx.model)
        val hasEventStreamResponse = operation.isOutputEventStream(ctx.model)

        // Determine the value of the Content-Type header based on input shape
        val contentTypeValue =
            if (hasEventStreamRequest) {
                "application/vnd.amazon.eventstream"
            } else {
                defaultContentType
            }

        // Determine the value of the Accept header based on output shape
        val acceptHeaderValue =
            if (hasEventStreamResponse) {
                "application/vnd.amazon.eventstream"
            } else {
                "application/cbor"
            }

        // Middleware to set smithy-protocol and Accept headers
        // Every request for the rpcv2Cbor protocol MUST contain a smithy-protocol header with the value of rpc-v2-cbor
        val smithyProtocolRequestHeaderMiddleware =
            MutateHeadersMiddleware(
                overrideHeaders =
                    mapOf(
                        "smithy-protocol" to "rpc-v2-cbor",
                        "Accept" to acceptHeaderValue,
                    ),
            )

        operationMiddleware.appendMiddleware(operation, smithyProtocolRequestHeaderMiddleware)
        operationMiddleware.appendMiddleware(operation, CborValidateResponseHeaderMiddleware())

        if (operation.hasHttpBody(ctx)) {
            operationMiddleware.appendMiddleware(
                operation,
                ContentTypeMiddleware(ctx.model, ctx.symbolProvider, contentTypeValue, true),
            )
        }

        // Only set Content-Length header if the request input shape doesn't have an event stream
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
