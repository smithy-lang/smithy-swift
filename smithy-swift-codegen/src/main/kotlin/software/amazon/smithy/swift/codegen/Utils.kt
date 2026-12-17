/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */

package software.amazon.smithy.swift.codegen
import software.amazon.smithy.aws.traits.protocols.AwsJson1_0Trait
import software.amazon.smithy.aws.traits.protocols.AwsJson1_1Trait
import software.amazon.smithy.model.shapes.ShapeId
import software.amazon.smithy.protocol.traits.Rpcv2CborTrait
import software.amazon.smithy.protocol.traits.Rpcv2JsonTrait
import software.amazon.smithy.swift.codegen.lang.reservedWords
import software.amazon.smithy.utils.CaseUtils

fun String.removeSurroundingBackticks() = removeSurrounding("`", "`")

/**
 * Creates an idiomatic name for swift enum cases given an optional name and value.
 * Uses either name or value attributes of EnumDefinition in that order and formats
 * them to camelCase after removing chars except alphanumeric, space and underscore.
 */
fun swiftEnumCaseName(
    name: String?,
    value: String,
    shouldBeEscaped: Boolean = true,
): String {
    val resolvedName = name ?: value
    var enumCaseName = CaseUtils.toCamelCase(resolvedName.replace(Regex("[^a-zA-Z0-9_ -]"), ""))
    if (!SwiftSymbolProvider.isValidSwiftIdentifier(enumCaseName)) {
        enumCaseName = "_$enumCaseName"
    }

    if (shouldBeEscaped && reservedWords.contains(enumCaseName)) {
        enumCaseName = SwiftSymbolProvider.escapeReservedWords(enumCaseName)
    }

    return enumCaseName
}

fun supportsStreamingAndIsRPC(protocolID: ShapeId): Boolean =
    arrayOf(
        AwsJson1_0Trait.ID,
        AwsJson1_1Trait.ID,
        Rpcv2CborTrait.ID,
        Rpcv2JsonTrait.ID,
    ).contains(protocolID)
