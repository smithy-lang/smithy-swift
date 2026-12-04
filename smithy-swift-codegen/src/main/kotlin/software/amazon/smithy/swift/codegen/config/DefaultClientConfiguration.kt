/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */

package software.amazon.smithy.swift.codegen.config

import software.amazon.smithy.codegen.core.Symbol
import software.amazon.smithy.swift.codegen.endpoints.EndpointTypes
import software.amazon.smithy.swift.codegen.integration.ProtocolGenerator
import software.amazon.smithy.swift.codegen.lang.AccessModifier
import software.amazon.smithy.swift.codegen.lang.Function
import software.amazon.smithy.swift.codegen.lang.FunctionParameter
import software.amazon.smithy.swift.codegen.model.toGeneric
import software.amazon.smithy.swift.codegen.model.toOptional
import software.amazon.smithy.swift.codegen.swiftmodules.ClientRuntimeTypes
import software.amazon.smithy.swift.codegen.swiftmodules.SmithyIdentityTypes
import software.amazon.smithy.swift.codegen.swiftmodules.SmithyRetriesAPITypes
import software.amazon.smithy.swift.codegen.swiftmodules.SwiftTypes

class DefaultClientConfiguration : ClientConfiguration {
    override val swiftProtocolName: Symbol = ClientRuntimeTypes.Core.DefaultClientConfiguration

    override fun getProperties(ctx: ProtocolGenerator.GenerationContext): Set<ConfigProperty> =
        setOf(
            ConfigProperty(
                "awsCredentialIdentityResolver",
                SmithyIdentityTypes.AWSCredentialIdentityResolver.toGeneric(),
                {
                    it.format("\$N()", SmithyIdentityTypes.StaticAWSCredentialIdentityResolver)
                },
            ),
            ConfigProperty(
                "region",
                SwiftTypes.String.toOptional(),
                { "nil" },
                false,
                false,
            ),
            ConfigProperty(
                "signingRegion",
                SwiftTypes.String.toOptional(),
                { "self.region" },
                false,
                false,
            ),
            ConfigProperty(
                "endpointResolver",
                EndpointTypes.EndpointResolver,
                { it.format("DefaultEndpointResolver()") },
                true,
            ),
            ConfigProperty(
                "telemetryProvider",
                ClientRuntimeTypes.Core.TelemetryProvider,
                { it.format("\$N.provider", ClientRuntimeTypes.Core.DefaultTelemetry) },
            ),
            ConfigProperty(
                "retryStrategyOptions",
                SmithyRetriesAPITypes.RetryStrategyOptions,
                { it.format("\$N.defaultRetryStrategyOptions", ClientRuntimeTypes.Core.ClientConfigurationDefaults) },
            ),
            ConfigProperty(
                "clientLogMode",
                ClientRuntimeTypes.Core.ClientLogMode,
                { it.format("\$N.defaultClientLogMode", ClientRuntimeTypes.Core.ClientConfigurationDefaults) },
            ),
            ConfigProperty(
                "disableClockSkewCorrection",
                SwiftTypes.Bool,
                { "false" },
            ),
            ConfigProperty("endpoint", SwiftTypes.String.toOptional()),
            ConfigProperty(
                "idempotencyTokenGenerator",
                ClientRuntimeTypes.Core.IdempotencyTokenGenerator,
                { it.format("\$N.defaultIdempotencyTokenGenerator", ClientRuntimeTypes.Core.ClientConfigurationDefaults) },
            ),
            ConfigProperty(
                "interceptorProviders",
                ClientRuntimeTypes.Composite.InterceptorProviders,
                { "[]" },
                accessModifier = AccessModifier.PublicPrivateSet,
            ),
        )

    override fun getMethods(ctx: ProtocolGenerator.GenerationContext): Set<Function> =
        setOf(
            Function(
                name = "addInterceptorProvider",
                renderBody = { writer ->
                    writer.write("self._interceptorProviders.append(\$N(provider))", ClientRuntimeTypes.Core.SendableInterceptorProviderBox)
                },
                parameters =
                    listOf(
                        FunctionParameter.NoLabel("provider", ClientRuntimeTypes.Core.InterceptorProvider),
                    ),
                isMutating = true,
            ),
        )
}
