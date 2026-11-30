/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */

package software.amazon.smithy.swift.codegen.aws.protocols.awsjson

import software.amazon.smithy.swift.codegen.SwiftWriter
import software.amazon.smithy.swift.codegen.integration.DefaultHTTPProtocolCustomizations
import software.amazon.smithy.swift.codegen.integration.Plugin
import software.amazon.smithy.swift.codegen.swiftmodules.SmithyAWSJSONTypes

open class AWSJSONCustomizations(
    private val version: String,
) : DefaultHTTPProtocolCustomizations() {
    override val plugins: List<Plugin> = listOf(AWSJSONPlugin())

    override fun renderClientProtocol(writer: SwiftWriter): String =
        writer.format("\$N(version: .v$version)", SmithyAWSJSONTypes.HTTPClientProtocol)
}
