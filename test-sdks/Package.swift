// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "SmithySwiftCodegenTests",
    platforms: [
        .macOS(.v11),
        .iOS(.v15),
        .tvOS(.v15),
        .watchOS(.v8),
    ],
    dependencies: [
        // Use local smithy-swift and latest unreleased (main branch) aws-crt-swift
        .package(name: "smithy-swift", path: ".."),
        .package(url: "https://github.com/awslabs/aws-crt-swift.git", branch: "main"),

        // ClientRuntime tests use swift-log.  Keep this spec same as in smithy-swift
        .package(url: "https://github.com/apple/swift-log.git", "1.0.0"..<"1.17.0"),

        // Generated test SDKs.  Models are in build/model.  Use them where Smithy generates them.
        // Run bash script ./scripts/codegen.sh from smithy-swift root to generate or regenerate these files
        testSDKPackage("AWSJSON"),
        testSDKPackage("AWSJSONErrors"),
        testSDKPackage("AWSJSONEventStream"),
        testSDKPackage("AWSQueryProtocol"),
        testSDKPackage("BigNum"),
        testSDKPackage("EC2QueryProtocol"),
        testSDKPackage("EndpointBDD"),
        testSDKPackage("EventStream"),
        testSDKPackage("HTTPBindings"),
        testSDKPackage("HTTPHeader"),
        testSDKPackage("HTTPLabel"),
        testSDKPackage("HTTPPayload"),
        testSDKPackage("HTTPPrefixHeaders"),
        testSDKPackage("HTTPQuery"),
        testSDKPackage("HTTPQueryParams"),
        testSDKPackage("JSONName"),
        testSDKPackage("MaxRecursion"),
        testSDKPackage("NullTolerance"),
        testSDKPackage("RestJSON1Response"),
        testSDKPackage("RestXMLProtocol"),
        testSDKPackage("RPCv2CBORErrors"),
        testSDKPackage("StringSerializer"),
        testSDKPackage("UnionDebugDescription"),
        testSDKPackage("Waiters"),
    ],
    targets: [
        .testTarget(
            name: "SmithySerializationTests",
            dependencies: [
                .product(name: "SmithySerialization", package: "smithy-swift"),
                testSDKProduct("StringSerializer"),
            ]
        ),
        .testTarget(
            name: "SmithyCBORTests",
            dependencies: [
                .product(name: "SmithyCBOR", package: "smithy-swift"),
                .product(name: "Smithy", package: "smithy-swift"),
                .product(name: "AwsCommonRuntimeKit", package: "aws-crt-swift"),
                testSDKProduct("BigNum"),
                testSDKProduct("MaxRecursion"),
                testSDKProduct("NullTolerance"),
            ]
        ),
        .testTarget(
            name: "EndpointBDDTests",
            dependencies: [
                .product(name: "ClientRuntime", package: "smithy-swift"),
                testSDKProduct("EndpointBDD"),
            ]
        ),
        .testTarget(
            name: "UnionDebugDescriptionTests",
            dependencies: [
                testSDKProduct("UnionDebugDescription"),
            ]
        ),
        .testTarget(
            name: "SmithyJSONTests",
            dependencies: [
                .product(name: "SmithyJSON", package: "smithy-swift"),
                .product(name: "SmithySerialization", package: "smithy-swift"),
                .product(name: "ClientRuntime", package: "smithy-swift"),
                .product(name: "SmithyTimestamps", package: "smithy-swift"),
                .product(name: "SmithyTestUtil", package: "smithy-swift"),
                testSDKProduct("AWSJSON"),
                testSDKProduct("BigNum"),
                testSDKProduct("JSONName"),
                testSDKProduct("NullTolerance"),
                testSDKProduct("MaxRecursion"),
            ]
        ),
        .testTarget(
            name: "SmithyWaitersTests",
            dependencies: [
                .product(name: "Smithy", package: "smithy-swift"),
                .product(name: "SmithyWaitersAPI", package: "smithy-swift"),
                testSDKProduct("Waiters"),
            ]
        ),
        .testTarget(
            name: "SmithyTests",
            dependencies: [
                .product(name: "Smithy", package: "smithy-swift"),
            ]
        ),
        .testTarget(
            name: "ClientRuntimeTests",
            dependencies: [
                .product(name: "ClientRuntime", package: "smithy-swift"),
                .product(name: "SmithyTestUtil", package: "smithy-swift"),
                .product(name: "SmithyStreams", package: "smithy-swift"),
                .product(name: "Logging", package: "swift-log"),
            ],
            resources: [ .process("Resources") ]
        ),
        .testTarget(
            name: "SmithySwiftNIOTests",
            dependencies: [
                .product(name: "SmithySwiftNIO", package: "smithy-swift"),
                .product(name: "SmithyTestUtil", package: "smithy-swift"),
            ]
        ),
        .testTarget(
            name: "SmithyHTTPClientTests",
            dependencies: [
                .product(name: "SmithyHTTPClient", package: "smithy-swift"),
                .product(name: "Smithy", package: "smithy-swift"),
                .product(name: "SmithyHTTPAPI", package: "smithy-swift"),
                .product(name: "SmithyTestUtil", package: "smithy-swift"),
                .product(name: "AwsCommonRuntimeKit", package: "aws-crt-swift")
            ]
        ),
        .testTarget(
            name: "SmithyXMLTests",
            dependencies: [
                .product(name: "SmithyXML", package: "smithy-swift"),
                .product(name: "SmithySerialization", package: "smithy-swift"),
                .product(name: "ClientRuntime", package: "smithy-swift"),
            ]
        ),
        .testTarget(
            name: "SmithyHTTPAuthTests",
            dependencies: [
                .product(name: "Smithy", package: "smithy-swift"),
                .product(name: "SmithyHTTPAuth", package: "smithy-swift"),
                .product(name: "SmithyHTTPAPI", package: "smithy-swift"),
                .product(name: "SmithyIdentity", package: "smithy-swift"),
                .product(name: "ClientRuntime", package: "smithy-swift"),
            ]
        ),
        .testTarget(
            name: "SmithyHTTPAuthAPITests",
            dependencies: [
                .product(name: "Smithy", package: "smithy-swift"),
                .product(name: "SmithyHTTPAuthAPI", package: "smithy-swift"),
                .product(name: "ClientRuntime", package: "smithy-swift"),
            ]
        ),
        .testTarget(
            name: "SmithyFormURLTests",
            dependencies: [
                .product(name: "Smithy", package: "smithy-swift"),
                .product(name: "SmithyFormURL", package: "smithy-swift"),
                .product(name: "SmithySerialization", package: "smithy-swift"),
                .product(name: "ClientRuntime", package: "smithy-swift"),
            ]
        ),
        .testTarget(
            name: "SmithyTimestampsTests",
            dependencies: [
                .product(name: "SmithyTimestamps", package: "smithy-swift"),
            ]
        ),
        .testTarget(
            name: "SmithyTestUtilTests",
            dependencies: [
                .product(name: "SmithyTestUtil", package: "smithy-swift"),
                .product(name: "SmithyStreams", package: "smithy-swift"),
                .product(name: "SmithyEventStreams", package: "smithy-swift"),
                .product(name: "SmithyEventStreamsAPI", package: "smithy-swift"),
            ]
        ),
        .testTarget(
            name: "SmithyEventStreamsTests",
            dependencies: [
                .product(name: "SmithyEventStreams", package: "smithy-swift"),
                .product(name: "SmithyHTTPAPI", package: "smithy-swift"),
                .product(name: "SmithyStreams", package: "smithy-swift"),
                .product(name: "SmithyAWSJSON", package: "smithy-swift"),
                .product(name: "SmithySerialization", package: "smithy-swift"),
                testSDKProduct("EventStream"),
            ]
        ),
        .testTarget(
            name: "SmithyIdentityTests",
            dependencies: [
                .product(name: "SmithyIdentity", package: "smithy-swift"),
                .product(name: "Smithy", package: "smithy-swift"),
            ]
        ),
        .testTarget(
            name: "SmithyWaitersAPITests",
            dependencies: [
                .product(name: "SmithyWaitersAPI", package: "smithy-swift"),
                .product(name: "Smithy", package: "smithy-swift"),
            ]
        ),
        .testTarget(
            name: "SmithyRetriesTests",
            dependencies: [
                .product(name: "SmithyRetries", package: "smithy-swift"),
                .product(name: "SmithyRetriesAPI", package: "smithy-swift"),
                .product(name: "ClientRuntime", package: "smithy-swift"),
                .product(name: "SmithyTestUtil", package: "smithy-swift"),
            ]
        ),
        .testTarget(
            name: "SmithyHTTPAPITests",
            dependencies: [
                .product(name: "SmithyHTTPAPI", package: "smithy-swift"),
                .product(name: "Smithy", package: "smithy-swift"),
                .product(name: "SmithyJSON", package: "smithy-swift"),
                .product(name: "SmithyTimestamps", package: "smithy-swift"),
                testSDKProduct("BigNum"),
                testSDKProduct("HTTPBindings"),
                testSDKProduct("HTTPHeader"),
                testSDKProduct("HTTPLabel"),
                testSDKProduct("HTTPPayload"),
                testSDKProduct("HTTPPrefixHeaders"),
                testSDKProduct("HTTPQuery"),
                testSDKProduct("HTTPQueryParams"),
            ]
        ),
        .testTarget(
            name: "SmithyAWSJSONTests",
            dependencies: [
                .product(name: "SmithyAWSJSON", package: "smithy-swift"),
                .product(name: "ClientRuntime", package: "smithy-swift"),
                .product(name: "Smithy", package: "smithy-swift"),
                .product(name: "SmithyEventStreams", package: "smithy-swift"),
                .product(name: "SmithyEventStreamsAPI", package: "smithy-swift"),
                .product(name: "SmithyHTTPAPI", package: "smithy-swift"),
                .product(name: "SmithySerialization", package: "smithy-swift"),
                .product(name: "SmithyStreams", package: "smithy-swift"),
                testSDKProduct("AWSJSONEventStream"),
                testSDKProduct("AWSJSONErrors"),
            ]
        ),
        .testTarget(
            name: "SmithyAWSQueryTests",
            dependencies: [
                .product(name: "SmithyAWSQuery", package: "smithy-swift"),
                .product(name: "ClientRuntime", package: "smithy-swift"),
                .product(name: "Smithy", package: "smithy-swift"),
                .product(name: "SmithyHTTPAPI", package: "smithy-swift"),
                testSDKProduct("AWSQueryProtocol"),
            ]
        ),
        .testTarget(
            name: "SmithyEC2QueryTests",
            dependencies: [
                .product(name: "SmithyEC2Query", package: "smithy-swift"),
                .product(name: "ClientRuntime", package: "smithy-swift"),
                .product(name: "Smithy", package: "smithy-swift"),
                .product(name: "SmithyHTTPAPI", package: "smithy-swift"),
                testSDKProduct("EC2QueryProtocol"),
            ]
        ),
        .testTarget(
            name: "SmithyRestXMLTests",
            dependencies: [
                .product(name: "SmithyRestXML", package: "smithy-swift"),
                .product(name: "ClientRuntime", package: "smithy-swift"),
                .product(name: "Smithy", package: "smithy-swift"),
                .product(name: "SmithyHTTPAPI", package: "smithy-swift"),
                .product(name: "SmithyStreams", package: "smithy-swift"),
                .product(name: "SmithySerialization", package: "smithy-swift"),
                testSDKProduct("RestXMLProtocol"),
                testSDKProduct("HTTPPayload"),
            ]
        ),
        .testTarget(
            name: "SmithyRPCv2CBORTests",
            dependencies: [
                .product(name: "SmithyRPCv2CBOR", package: "smithy-swift"),
                .product(name: "ClientRuntime", package: "smithy-swift"),
                .product(name: "Smithy", package: "smithy-swift"),
                .product(name: "SmithyHTTPAPI", package: "smithy-swift"),
                testSDKProduct("RPCv2CBORErrors"),
            ]
        ),
        .testTarget(
            name: "SmithyRestJSON1Tests",
            dependencies: [
                .product(name: "SmithyRestJSON1", package: "smithy-swift"),
                .product(name: "Smithy", package: "smithy-swift"),
                .product(name: "SmithyHTTPAPI", package: "smithy-swift"),
                .product(name: "SmithyStreams", package: "smithy-swift"),
                .product(name: "SmithySerialization", package: "smithy-swift"),
                .product(name: "ClientRuntime", package: "smithy-swift"),
                testSDKProduct("HTTPPayload"),
                testSDKProduct("RestJSON1Response"),
            ]
        ),
        .testTarget(
            name: "SmithyStreamsTests",
            dependencies: [
                .product(name: "SmithyStreams", package: "smithy-swift"),
                .product(name: "Smithy", package: "smithy-swift"),
            ]
        ),
        .testTarget(
            name: "SmithyCodegenCoreTests",
            dependencies: [
                .product(name: "SmithyCodegenCore", package: "smithy-swift"),
            ],
            resources: [ .process("Resources") ]
        ),
    ]
)

private func testSDKPackage(_ name: String) -> Package.Dependency {
    .package(
        name: "\(name)TestSDK",
        path: "build/smithyprojections/test-sdks/\(name)/swift-codegen/\(name)TestSDK"
    )
}

private func testSDKProduct(_ name: String) -> Target.Dependency {
    .product(name: "\(name)TestSDK", package: "\(name)TestSDK")
}
