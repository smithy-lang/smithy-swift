/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */

package software.amazon.smithy.swift.codegen.protocols.rpcv2json

import software.amazon.smithy.codegen.core.Symbol
import software.amazon.smithy.model.traits.TimestampFormatTrait
import software.amazon.smithy.swift.codegen.SwiftWriter
import software.amazon.smithy.swift.codegen.integration.DefaultHTTPProtocolCustomizations
import software.amazon.smithy.swift.codegen.integration.HttpProtocolServiceClient
import software.amazon.smithy.swift.codegen.integration.ProtocolGenerator
import software.amazon.smithy.swift.codegen.integration.ServiceConfig
import software.amazon.smithy.swift.codegen.swiftmodules.ClientRuntimeTypes
import software.amazon.smithy.swift.codegen.swiftmodules.SmithyRPCv2JSONTypes

open class RpcV2JsonCustomizations : DefaultHTTPProtocolCustomizations() {
    override fun serviceClient(
        ctx: ProtocolGenerator.GenerationContext,
        writer: SwiftWriter,
        serviceConfig: ServiceConfig,
    ): HttpProtocolServiceClient = HttpProtocolServiceClient(ctx, writer, serviceConfig)

    override val endpointMiddlewareSymbol: Symbol = ClientRuntimeTypes.Core.EndpointResolverMiddleware

    override val unknownServiceErrorSymbol: Symbol = ClientRuntimeTypes.Http.UnknownHttpServiceError

    // rpcv2Json always uses epoch-seconds; the timestampFormat trait is ignored.
    override val defaultTimestampFormat = TimestampFormatTrait.Format.EPOCH_SECONDS

    override fun renderClientProtocol(writer: SwiftWriter): String = writer.format("\$N()", SmithyRPCv2JSONTypes.HTTPClientProtocol)
}
