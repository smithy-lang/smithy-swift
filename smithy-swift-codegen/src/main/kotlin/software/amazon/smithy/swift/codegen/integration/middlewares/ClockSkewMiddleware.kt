/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */

package software.amazon.smithy.swift.codegen.integration.middlewares

import software.amazon.smithy.codegen.core.Symbol
import software.amazon.smithy.codegen.core.SymbolProvider
import software.amazon.smithy.model.Model
import software.amazon.smithy.model.shapes.OperationShape
import software.amazon.smithy.swift.codegen.SwiftWriter
import software.amazon.smithy.swift.codegen.integration.ProtocolGenerator
import software.amazon.smithy.swift.codegen.middleware.MiddlewareRenderable

class ClockSkewMiddleware(
    val model: Model,
    val symbolProvider: SymbolProvider,
    val clockSkewErrorClassifierSymbol: Symbol,
    /**
     * Swift expression for the client's `ClientSkew?`. Defaults to the client class's property;
     * presigners, which render in a context without `self.clientSkew`, pass the name of a local.
     */
    val clientSkewExpression: String = "self.clientSkew",
) : MiddlewareRenderable {
    override val name = "ClockSkewMiddleware"

    override fun render(
        ctx: ProtocolGenerator.GenerationContext,
        writer: SwiftWriter,
        op: OperationShape,
        operationStackName: String,
    ) {
        writer.write("builder.clientSkew(\$L)", clientSkewExpression)
        writer.write("builder.clockSkewErrorClassifier(\$N.classifier())", clockSkewErrorClassifierSymbol)
    }
}
