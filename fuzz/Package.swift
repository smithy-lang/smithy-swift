// swift-tools-version: 6.0

import Foundation
import PackageDescription

// The fuzzer is only built when requested, since its entry point is provided by libFuzzer, which is not included in
// Xcode's toolchains.  See README.md.
let isFuzzerEnabled = ProcessInfo.processInfo.environment["SMITHY_SWIFT_FUZZ"] != nil

let package = Package(
    name: "smithy-swift-fuzz",
    platforms: [.macOS(.v11)],
    dependencies: [
        .package(name: "smithy-swift", path: ".."),
    ],
    targets: [
        // The properties that are checked for every input.
        .target(
            name: "JSONDeserializerChecks",
            dependencies: [
                .product(name: "Smithy", package: "smithy-swift"),
                .product(name: "SmithyJSON", package: "smithy-swift"),
                .product(name: "SmithySerialization", package: "smithy-swift"),
            ]
        ),
        // Runs the checks on every file in the corpus.  Needs no fuzzing engine, so it runs on any platform.
        .testTarget(
            name: "JSONDeserializerFuzzTests",
            dependencies: ["JSONDeserializerChecks"]
        ),
    ] + (isFuzzerEnabled ? [
        .executableTarget(
            name: "JSONDeserializerFuzzer",
            dependencies: ["JSONDeserializerChecks"],
            swiftSettings: [.unsafeFlags(["-parse-as-library"])]
        ),
    ] : [])
)
