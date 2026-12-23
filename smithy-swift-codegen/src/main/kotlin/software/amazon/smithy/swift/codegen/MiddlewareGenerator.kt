/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */

package software.amazon.smithy.swift.codegen

/*
Generates a swift middleware struct like the following:

public struct {name}Middleware {

    {members}

    {init}
}
{extensions}
 */
class MiddlewareGenerator(
    private val writer: SwiftWriter,
    private val middleware: Middleware,
) {
    fun generate() {
        writer.openBlock("public struct \$L {", "}", middleware.typeName) {
            middleware.properties.forEach {
                val memberName = it.key
                val memberType = it.value
                writer.write("let $memberName: \$N", memberType)
                writer.write("")
            }
            middleware.generateInit()
        }

        middleware.renderExtensions()
    }
}
