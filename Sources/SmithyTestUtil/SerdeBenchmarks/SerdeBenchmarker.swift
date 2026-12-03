//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Foundation

public struct SerdeBenchmarker {

    public enum TestType {
        case request
        case response
    }

    public init() {}

    public func test(
        id: String,
        type: TestType,
        path: String,
        telemetryProvider: SerdeBenchmarkTelemetryProvider,
        operation: () async throws -> Void
    ) async throws {
        // Run one benchmark at a time, even when tests run in parallel, so that benchmarks do not skew
        // each other's timings or overwrite each other's results.
        await SerdeBenchmarkLock.shared.acquire()
        do {
            try await run(id: id, type: type, path: path, telemetryProvider: telemetryProvider, operation: operation)
        } catch {
            await SerdeBenchmarkLock.shared.release()
            throw error
        }
        await SerdeBenchmarkLock.shared.release()
    }

    private func run(
        id: String,
        type: TestType,
        path: String,
        telemetryProvider: SerdeBenchmarkTelemetryProvider,
        operation: () async throws -> Void
    ) async throws {
        // Parameters for serde benchmark repeated runs
        let warmups = 1000
        let minRuns = 1000
        let maxRuns = 10000
        let maxDuration: Foundation.TimeInterval = 30.0

        var n = 0
        var elapsedTime: Foundation.TimeInterval = 0.0
        var measurements: [Double] = []

        // Test for at least minRuns, no matter how long it takes
        // Once minRuns is met, test until either maxRuns or elapsedTime is reached
        let start = Foundation.Date()
        while (n <= warmups + minRuns) || ((n <= warmups + maxRuns) && (elapsedTime <= maxDuration)) {
            _ = try await operation()
            if n > warmups {
                let measurement = switch type {
                case .request:
                    telemetryProvider.requestHistogram.value
                case .response:
                    telemetryProvider.responseHistogram.value
                }
                measurements.append(measurement)
            }
            n += 1
            elapsedTime = Foundation.Date().timeIntervalSince(start)
        }

        let serdeBenchmark = SerdeBenchmark(id: id, measurements: measurements)
        try SerdeBenchmarkReport.update(at: path, with: serdeBenchmark)
    }
}
