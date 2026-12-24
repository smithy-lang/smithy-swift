/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */

package software.amazon.smithy.swift.codegen

import software.amazon.smithy.codegen.core.CodegenException
import software.amazon.smithy.codegen.core.SymbolDependency

class SwiftDependency(
    override val target: String,
    private val branch: String? = null,
    private val version: String,
    private val location: String,
    private val localPath: String,
    override var packageName: String,
    private val distributionMethod: DistributionMethod = DistributionMethod.GIT,
) : Dependency {
    /**
     * How the dependency's package is distributed.
     *
     * For [GIT], `location` is the package's Git URL.  For [SPR], `location` is the package's
     * Swift Package Registry scope, and the package is identified as `<scope>.<packageName>`.
     */
    enum class DistributionMethod {
        SPR,
        GIT,
    }

    companion object {
        private const val SMITHY_SWIFT_VERSION_RESOURCE = "Package.version"

        /**
         * The current version of smithy-swift, from smithy-swift's `Package.version` file.
         *
         * The file is bundled into this package's resources at build time.
         */
        val SMITHY_SWIFT_VERSION: String =
            SwiftDependency::class.java
                .getResource(SMITHY_SWIFT_VERSION_RESOURCE)
                ?.readText()
                ?.trim()
                ?.takeIf { it.isNotEmpty() }
                ?: throw CodegenException("Missing or empty bundled resource $SMITHY_SWIFT_VERSION_RESOURCE")

        val NONE =
            SwiftDependency(
                "",
                "",
                "",
                "",
                "",
                "",
            )
        val SWIFT =
            SwiftDependency(
                "Swift",
                "",
                "",
                "",
                "",
                "",
            )
        val SWIFT_TESTING =
            SwiftDependency(
                "Testing",
                null,
                "",
                "",
                "",
                "",
            )
        val CLIENT_RUNTIME = smithySwiftDependency("ClientRuntime")
        val SMITHY = smithySwiftDependency("Smithy")
        val SMITHY_SERIALIZATION = smithySwiftDependency("SmithySerialization")
        val SMITHY_IDENTITY = smithySwiftDependency("SmithyIdentity")
        val SMITHY_RETRIES_API = smithySwiftDependency("SmithyRetriesAPI")
        val SMITHY_RETRIES = smithySwiftDependency("SmithyRetries")
        val SMITHY_HTTP_API = smithySwiftDependency("SmithyHTTPAPI")
        val SMITHY_HTTP_AUTH_API = smithySwiftDependency("SmithyHTTPAuthAPI")
        val SMITHY_HTTP_AUTH = smithySwiftDependency("SmithyHTTPAuth")
        val SMITHY_STREAMS = smithySwiftDependency("SmithyStreams")
        val SMITHY_EVENT_STREAMS_API = smithySwiftDependency("SmithyEventStreamsAPI")
        val SMITHY_EVENT_STREAMS = smithySwiftDependency("SmithyEventStreams")
        val SMITHY_TEST_UTIL = smithySwiftDependency("SmithyTestUtil")
        val SMITHY_READ_WRITE = smithySwiftDependency("SmithyReadWrite")
        val SMITHY_TIMESTAMPS = smithySwiftDependency("SmithyTimestamps")
        val SMITHY_XML = smithySwiftDependency("SmithyXML")
        val SMITHY_JSON = smithySwiftDependency("SmithyJSON")
        val SMITHY_FORM_URL = smithySwiftDependency("SmithyFormURL")
        val SMITHY_WAITERS_API = smithySwiftDependency("SmithyWaitersAPI")
        val SMITHY_RESTJSON1 = smithySwiftDependency("SmithyRestJSON1")
        val SMITHY_RESTXML = smithySwiftDependency("SmithyRestXML")
        val SMITHY_AWSJSON = smithySwiftDependency("SmithyAWSJSON")
        val SMITHY_AWS_QUERY = smithySwiftDependency("SmithyAWSQuery")
        val SMITHY_EC2_QUERY = smithySwiftDependency("SmithyEC2Query")
        val SMITHY_RPCV2CBOR = smithySwiftDependency("SmithyRPCv2CBOR")

        fun smithySwiftDependency(name: String): SwiftDependency =
            SwiftDependency(
                name,
                "main",
                SMITHY_SWIFT_VERSION,
                "https://github.com/smithy-lang/smithy-swift",
                "../../../smithy-swift",
                "smithy-swift",
            )
    }

    override fun getDependencies(): List<SymbolDependency> = listOf(toSymbolDependency())

    private fun toSymbolDependency(): SymbolDependency {
        val builder =
            SymbolDependency
                .builder()
                .putProperty("target", target)
                .putProperty("branch", branch)
                .putProperty("localPath", localPath)
                .packageName(packageName)
                .version(version)
        when (distributionMethod) {
            DistributionMethod.GIT -> builder.putProperty("url", location)
            DistributionMethod.SPR -> builder.putProperty("scope", location)
        }
        return builder.build()
    }
}
