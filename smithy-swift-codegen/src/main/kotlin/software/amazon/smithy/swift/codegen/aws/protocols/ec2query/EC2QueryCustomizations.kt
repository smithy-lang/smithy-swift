/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */

package software.amazon.smithy.swift.codegen.aws.protocols.ec2query

import software.amazon.smithy.swift.codegen.SwiftWriter
import software.amazon.smithy.swift.codegen.integration.DefaultHTTPProtocolCustomizations
import software.amazon.smithy.swift.codegen.integration.Plugin
import software.amazon.smithy.swift.codegen.integration.ProtocolGenerator
import software.amazon.smithy.swift.codegen.swiftmodules.SmithyEC2QueryTypes

open class EC2QueryCustomizations : DefaultHTTPProtocolCustomizations() {
    override val plugins: List<Plugin> = listOf(EC2QueryPlugin())

    // Every ec2Query request carries the service's version.
    override fun renderClientProtocol(
        ctx: ProtocolGenerator.GenerationContext,
        writer: SwiftWriter,
    ): String = writer.format("\$N(version: \$S)", SmithyEC2QueryTypes.HTTPClientProtocol, ctx.service.version)
}
