package software.amazon.smithy.swift.codegen.manifestanddocs

/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */

import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.string.shouldNotContain
import io.kotest.matchers.string.shouldStartWith
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Test
import software.amazon.smithy.model.node.Node
import software.amazon.smithy.swift.codegen.PackageManifestGenerator
import software.amazon.smithy.swift.codegen.SwiftDependency
import software.amazon.smithy.swift.codegen.SwiftSettings
import software.amazon.smithy.swift.codegen.TestContext
import software.amazon.smithy.swift.codegen.getSettingsNode
import software.amazon.smithy.swift.codegen.protocolgeneratormocks.MockHTTPAWSJson11ProtocolGenerator
import java.io.File
import kotlin.io.path.Path

class PackageManifestGeneratorTests {
    private val testContext = setupTests("simple-service-with-operation-and-dependency.smithy", "smithy.example#Example")

    @Test
    fun `it starts with a swift-tools-version statement`() {
        val packageManifest = testContext.manifest.getFileString(Path("MockSDK/Package.swift")).get()
        assertNotNull(packageManifest)
        packageManifest.shouldStartWith("// swift-tools-version: 5.5.0")
    }

    @Test
    fun `it renders package manifest file with macOS and iOS platforms block`() {
        val packageManifest = testContext.manifest.getFileString("MockSDK/Package.swift").get()
        assertNotNull(packageManifest)
        val expected = """
    platforms: [
        .macOS(.v11),
        .iOS(.v15),
        .tvOS(.v15),
        .watchOS(.v8),
    ],
"""
        packageManifest.shouldContain(expected)
    }

    @Test
    fun `it renders package manifest file with single library in product block`() {
        val packageManifest = testContext.manifest.getFileString("MockSDK/Package.swift").get()
        assertNotNull(packageManifest)
        val expected = """
    products: [
        .library(name: "MockSDK", targets: ["MockSDK"])
    ],
"""
        packageManifest.shouldContain(expected)
    }

    @Test
    fun `it renders package manifest file with dependencies`() {
        val packageManifest = testContext.manifest.getFileString("MockSDK/Package.swift").get()
        assertNotNull(packageManifest)
        val expected = """
    dependencies: [
        .package(url: "https://github.com/smithy-lang/smithy-swift", exact: "${SwiftDependency.SMITHY_SWIFT_VERSION}"),
    ],
"""
        packageManifest.shouldContain(expected)
    }

    @Test
    fun `it renders package manifest file with target and test target`() {
        val packageManifest = testContext.manifest.getFileString("MockSDK/Package.swift").get()
        assertNotNull(packageManifest)
        val expected = """
    targets: [
        .target(
            name: "MockSDK",
            dependencies: [
                .product(
                    name: "ClientRuntime",
                    package: "smithy-swift"
                ),
            ],
            plugins: [
                .plugin(
                    name: "SmithyCodeGeneratorPlugin",
                    package: "smithy-swift"
                ),
            ]
        ),
        .testTarget(
            name: "MockSDKTests",
            dependencies: [
                "MockSDK",
                .product(
                    name: "SmithyTestUtil",
                    package: "smithy-swift"
                ),
            ]
        )
    ]
"""
        packageManifest.shouldContain(expected)
    }

    @Test
    fun `it omits the test target when generateTestTarget is false`() {
        val context =
            setupTests(
                "simple-service-with-operation-and-dependency.smithy",
                "smithy.example#Example",
                generateTestTarget = false,
            )
        val packageManifest = context.manifest.getFileString("MockSDK/Package.swift").get()
        assertNotNull(packageManifest)
        val expected = """
            plugins: [
                .plugin(
                    name: "SmithyCodeGeneratorPlugin",
                    package: "smithy-swift"
                ),
            ]
        ),
    ]
"""
        packageManifest.shouldContain(expected)
        packageManifest.shouldNotContain(".testTarget(")
        packageManifest.shouldNotContain("SmithyTestUtil")
    }

    @Test
    fun `it uses the smithy-swift version from Package version`() {
        val packageVersion = File("../Package.version").readText().trim()
        SwiftDependency.SMITHY_SWIFT_VERSION.shouldBe(packageVersion)
    }

    @Test
    fun `it renders registry dependencies by package ID`() {
        val registryDependency =
            SwiftDependency(
                "AWSClientRuntime",
                "main",
                "1.2.3",
                "aws-sdk-swift",
                "",
                "AWSClientRuntime",
                SwiftDependency.DistributionMethod.SPR,
            )
        val context =
            setupTests(
                "simple-service-with-operation-and-dependency.smithy",
                "smithy.example#Example",
                listOf(registryDependency),
            )
        val packageManifest = context.manifest.getFileString("MockSDK/Package.swift").get()
        assertNotNull(packageManifest)
        val expectedDependencies = """
    dependencies: [
        .package(id: "aws-sdk-swift.AWSClientRuntime", exact: "1.2.3"),
        .package(url: "https://github.com/smithy-lang/smithy-swift", exact: "${SwiftDependency.SMITHY_SWIFT_VERSION}"),
    ],
"""
        packageManifest.shouldContain(expectedDependencies)
        val expectedProduct = """
                .product(
                    name: "AWSClientRuntime",
                    package: "aws-sdk-swift.AWSClientRuntime"
                ),
"""
        packageManifest.shouldContain(expectedProduct)
    }

    @Test
    fun `it uses versions from the dependencyVersions setting`() {
        val registryDependency =
            SwiftDependency(
                "AWSClientRuntime",
                "main",
                "1.2.3",
                "aws-sdk-swift",
                "",
                "AWSClientRuntime",
                SwiftDependency.DistributionMethod.SPR,
            )
        val context =
            setupTests(
                "simple-service-with-operation-and-dependency.smithy",
                "smithy.example#Example",
                listOf(registryDependency),
                mapOf(
                    "aws-sdk-swift" to "4.5.6",
                    "https://github.com/smithy-lang/smithy-swift" to "7.8.9",
                ),
            )
        val packageManifest = context.manifest.getFileString("MockSDK/Package.swift").get()
        assertNotNull(packageManifest)
        val expected = """
    dependencies: [
        .package(id: "aws-sdk-swift.AWSClientRuntime", exact: "4.5.6"),
        .package(url: "https://github.com/smithy-lang/smithy-swift", exact: "7.8.9"),
    ],
"""
        packageManifest.shouldContain(expected)
    }

    private fun setupTests(
        smithyFile: String,
        serviceShapeId: String,
        additionalDependencies: List<SwiftDependency> = emptyList(),
        dependencyVersions: Map<String, String> = emptyMap(),
        generateTestTarget: Boolean = true,
    ): TestContext {
        val testContext =
            TestContext.initContextFrom(smithyFile, serviceShapeId, MockHTTPAWSJson11ProtocolGenerator()) { model ->
                val versionsNode = Node.objectNode(dependencyVersions.map { (key, value) -> Node.from(key) to Node.from(value) }.toMap())
                val settingsNode =
                    getSettingsNode(serviceShapeId, "MockSDK", "2019-12-16", "MockSDKID")
                        .withMember(SwiftSettings.DEPENDENCY_VERSIONS, versionsNode)
                        .withMember(SwiftSettings.GENERATE_TEST_TARGET, generateTestTarget)
                SwiftSettings.from(model, settingsNode)
            }
        testContext.generationCtx.delegator.useFileWriter("xyz.swift") { writer ->
            writer.addDependency(SwiftDependency.CLIENT_RUNTIME)
            writer.addDependency(SwiftDependency.SMITHY_TEST_UTIL)
            additionalDependencies.forEach { writer.addDependency(it) }
        }
        PackageManifestGenerator(testContext.context).writePackageManifest(testContext.generationCtx.delegator.dependencies)
        testContext.generationCtx.delegator.flushWriters()
        return testContext
    }
}
