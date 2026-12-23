//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Foundation
import Smithy
import SmithyHTTPAPI
import SmithyHTTPAuthAPI
import SmithyIdentityAPI
import SmithyRetries
import SmithyRetriesAPI
import SmithyTelemetryAPI
import struct SmithyTestUtil.SelectNoAuthScheme
import XCTest

@testable import ClientRuntime

/// Replays the cross-SDK Clock Skew Correction SEP test vectors (`clock-skew-test-cases.json`) through the
/// orchestrator, using the vectors' client times in place of the system clock.
final class ClockSkewSEPTests: XCTestCase {

    // MARK: - Test vector model

    struct Vectors: Decodable {
        let tests: [Vector]
    }

    struct Vector: Decodable {
        let description: String
        let operations: [Operation]
    }

    struct Operation: Decodable {
        let initialClientSkew: Int
        let maxAttempts: Int?
        let attempts: [Attempt]
        let expectedClientSkew: Int
        let expectedOutcome: String
    }

    struct Attempt: Decodable {
        let clientTimeAtSend: Date
        let clientTimeAtReceive: Date
        let expectedSigningTime: Date
        let response: Response
    }

    struct Response: Decodable {
        let statusCode: Int
        let headers: [String: String]
        let errorCode: String?
    }

    // MARK: - Test doubles

    struct TestInput {}

    struct TestOutput {}

    struct TestServiceError: Error, ServiceError {
        let typeName: String?
        var message: String?
    }

    /// Hands out the `clientTimeAtSend` and `clientTimeAtReceive` of each scripted attempt, in order.
    final class ScriptedClock: @unchecked Sendable {
        private let times: [Date]
        private var index = 0

        init(attempts: [Attempt]) {
            times = attempts.flatMap { [$0.clientTimeAtSend, $0.clientTimeAtReceive] }
        }

        func now() -> Date {
            defer { index += 1 }
            return times[index]
        }
    }

    final class ScriptedExecuteRequest: ExecuteRequest, @unchecked Sendable {
        private let attempts: [Attempt]
        private(set) var requestCount = 0

        init(attempts: [Attempt]) {
            self.attempts = attempts
        }

        func execute(request: HTTPRequest, attributes: Context) async throws -> HTTPResponse {
            defer { requestCount += 1 }
            let response = attempts[requestCount].response
            var headers = response.headers
            headers["x-test-error-code"] = response.errorCode
            return HTTPResponse(
                headers: Headers(headers),
                body: .noStream,
                statusCode: HTTPStatusCode(rawValue: response.statusCode) ?? .internalServerError
            )
        }
    }

    final class SigningTimeRecorder: @unchecked Sendable {
        private let attempts: [Attempt]
        private(set) var signingTimes: [Date] = []

        init(attempts: [Attempt]) {
            self.attempts = attempts
        }

        func record(attributes: Context) {
            let send = attempts[signingTimes.count].clientTimeAtSend
            signingTimes.append(send.addingTimeInterval(attributes.attemptClockSkew ?? 0.0))
        }
    }

    private struct ImmediateBackoffStrategy: RetryBackoffStrategy {
        func computeNextBackoffDelay(attempt: Int) -> TimeInterval { 0.0 }
    }

    // Error codes from the Clock Skew Errors section of the Retry Behavior SEP.
    private static let clockSkewCodes: Set = [
        "InvalidSignatureException",
        "SignatureDoesNotMatch",
        "AuthFailure",
        "RequestTimeTooSkewed",
        "AccessDeniedException",
    ]

    private static let defaultMaxAttempts = 3

    // MARK: - Tests

    func test_sepVectors() async throws {
        let vectors = try loadVectors()
        XCTAssertFalse(vectors.tests.isEmpty)

        for vector in vectors.tests {
            let clientSkew = ClientSkew()
            for (index, operation) in vector.operations.enumerated() {
                let label = "\(vector.description), operation \(index)"
                if index == 0 {
                    clientSkew.value = TimeInterval(operation.initialClientSkew)
                }
                XCTAssertEqual(clientSkew.value, TimeInterval(operation.initialClientSkew), label)
                try await run(operation, clientSkew: clientSkew, label: label)
            }
        }
    }

    func test_sepVectors_withClockSkewCorrectionDisabled_neverAppliesRecordsOrRetriesOnSkew() async throws {
        let vectors = try loadVectors()
        for vector in vectors.tests {
            for (index, operation) in vector.operations.enumerated() {
                let label = "\(vector.description), operation \(index)"
                let attempts = [operation.attempts[0]]
                let executeRequest = ScriptedExecuteRequest(attempts: attempts)
                let recorder = SigningTimeRecorder(attempts: attempts)
                let builder = makeBuilder(
                    attempts: attempts,
                    executeRequest: executeRequest,
                    recorder: recorder,
                    maxAttempts: Self.defaultMaxAttempts
                ).clientSkew(nil)

                _ = try? await builder.build().execute(input: TestInput())

                XCTAssertEqual(executeRequest.requestCount, 1, label)
                XCTAssertEqual(
                    recorder.signingTimes,
                    [attempts[0].clientTimeAtSend],
                    "\(label): signing time must not be adjusted"
                )
            }
        }
    }

    func test_clientSkewIsSharedBetweenOperationsButAttemptSkewIsNot() async throws {
        let clientSkew = ClientSkew()
        let attempts = try [
            attempt(send: "2026-01-01T00:00:00Z", receive: "2026-01-01T00:00:01Z", date: "Thu, 01 Jan 2026 00:05:01 GMT")
        ]
        try await runOne(attempts: attempts, clientSkew: clientSkew)
        XCTAssertEqual(clientSkew.value, 300.0)

        // A new operation is seeded from ClientSkew, so it signs 300 seconds ahead.
        let second = try [
            attempt(send: "2026-01-01T00:01:00Z", receive: "2026-01-01T00:01:01Z", date: "Thu, 01 Jan 2026 00:06:01 GMT")
        ]
        let recorder = try await runOne(attempts: second, clientSkew: clientSkew)
        XCTAssertEqual(recorder.signingTimes, [second[0].clientTimeAtSend.addingTimeInterval(300)])
    }

    // MARK: - Legacy clock skew provider

    private func failure(code: String, date: String? = nil) -> Attempt {
        let formatter = ISO8601DateFormatter()
        var headers = ["x-test-error-code": code]
        if let date { headers["Date"] = date }
        return Attempt(
            clientTimeAtSend: formatter.date(from: "2026-01-01T00:00:00Z")!,
            clientTimeAtReceive: formatter.date(from: "2026-01-01T00:00:01Z")!,
            expectedSigningTime: formatter.date(from: "2026-01-01T00:00:00Z")!,
            response: Response(statusCode: 403, headers: headers, errorCode: code)
        )
    }

    private func success(date: String? = nil) -> Attempt {
        let formatter = ISO8601DateFormatter()
        return Attempt(
            clientTimeAtSend: formatter.date(from: "2026-01-01T00:00:00Z")!,
            clientTimeAtReceive: formatter.date(from: "2026-01-01T00:00:01Z")!,
            expectedSigningTime: formatter.date(from: "2026-01-01T00:00:00Z")!,
            response: Response(statusCode: 200, headers: date.map { ["Date": $0] } ?? [:], errorCode: nil)
        )
    }

    /// Runs one operation with a legacy provider and returns what happened.
    private func runLegacy(
        host: String,
        attempts: [Attempt],
        clientSkew: ClientSkew? = nil,
        provider: @escaping @Sendable (HTTPRequest, HTTPResponse, Error, TimeInterval?) -> TimeInterval?
    ) async -> (succeeded: Bool, requests: Int, signingTimes: [Date]) {
        let executeRequest = ScriptedExecuteRequest(attempts: attempts)
        let recorder = SigningTimeRecorder(attempts: attempts)
        let builder = makeBuilder(
            attempts: attempts,
            executeRequest: executeRequest,
            recorder: recorder,
            maxAttempts: Self.defaultMaxAttempts,
            host: host
        ).clientSkew(clientSkew)
        builder.clockSkewProvider(provider)
        do {
            _ = try await builder.build().execute(input: TestInput())
            return (true, executeRequest.requestCount, recorder.signingTimes)
        } catch {
            return (false, executeRequest.requestCount, recorder.signingTimes)
        }
    }

    func test_legacyProvider_changedSkewIsStoredPerHostAndRetried() async throws {
        let host = "legacy-changed-\(UUID().uuidString)"
        let attempts = [failure(code: "Skewed"), success()]
        let result = await runLegacy(host: host, attempts: attempts) { _, _, error, previous in
            (error as? ServiceError)?.typeName == "Skewed" ? 300 : previous
        }

        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(result.requests, 2)
        XCTAssertEqual(result.signingTimes[0], attempts[0].clientTimeAtSend)
        XCTAssertEqual(result.signingTimes[1], attempts[1].clientTimeAtSend.addingTimeInterval(300))
        let stored = await ClockSkewStore.shared.clockSkew(host: host)
        XCTAssertEqual(stored, 300)
    }

    func test_legacyProvider_unchangedSkewIsNotRetried() async throws {
        let host = "legacy-unchanged-\(UUID().uuidString)"
        _ = await ClockSkewStore.shared.setClockSkew(host: host) { _ in 300 }
        let attempts = [failure(code: "NotSkew"), success()]
        let result = await runLegacy(host: host, attempts: attempts) { _, _, _, previous in previous }

        XCTAssertFalse(result.succeeded)
        XCTAssertEqual(result.requests, 1)
        let stored = await ClockSkewStore.shared.clockSkew(host: host)
        XCTAssertEqual(stored, 300)
    }

    func test_legacyProvider_returningNilClearsTheStoredSkewAndRetries() async throws {
        let host = "legacy-cleared-\(UUID().uuidString)"
        _ = await ClockSkewStore.shared.setClockSkew(host: host) { _ in 300 }
        let attempts = [failure(code: "Resynced"), success()]
        let result = await runLegacy(host: host, attempts: attempts) { _, _, _, _ in nil }

        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(result.requests, 2)
        XCTAssertEqual(result.signingTimes[0], attempts[0].clientTimeAtSend.addingTimeInterval(300))
        XCTAssertEqual(result.signingTimes[1], attempts[1].clientTimeAtSend)
        let stored = await ClockSkewStore.shared.clockSkew(host: host)
        XCTAssertNil(stored)
    }

    func test_legacyProvider_signsWithTheSkewStoredForTheHost() async throws {
        let host = "legacy-signs-\(UUID().uuidString)"
        _ = await ClockSkewStore.shared.setClockSkew(host: host) { _ in 120 }
        let attempts = [success()]
        let result = await runLegacy(host: host, attempts: attempts) { _, _, _, previous in previous }

        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(result.signingTimes, [attempts[0].clientTimeAtSend.addingTimeInterval(120)])
        let otherHost = await ClockSkewStore.shared.clockSkew(host: "some-other-host")
        XCTAssertNil(otherHost)
    }

    func test_legacyProvider_replacesTheBuiltInCorrection() async throws {
        let host = "legacy-precedence-\(UUID().uuidString)"
        let clientSkew = ClientSkew()

        // A response with a skewed Date does not feed ClientSkew when a provider is set.
        let ok = await runLegacy(
            host: host,
            attempts: [success(date: "Thu, 01 Jan 2026 00:10:01 GMT")],
            clientSkew: clientSkew
        ) { _, _, _, previous in previous }
        XCTAssertTrue(ok.succeeded)
        XCTAssertEqual(clientSkew.value, 0)

        // A built-in skew error code is not retried on the built-in rules. Only the provider decides.
        let failed = await runLegacy(
            host: host,
            attempts: [failure(code: "RequestTimeTooSkewed", date: "Thu, 01 Jan 2026 00:10:01 GMT"), success()],
            clientSkew: clientSkew
        ) { _, _, _, previous in previous }
        XCTAssertFalse(failed.succeeded)
        XCTAssertEqual(failed.requests, 1)
        XCTAssertEqual(clientSkew.value, 0)
    }

    func test_candidateSkew_isDateMinusResponseReceiptTime() {
        let sent = Date(timeIntervalSince1970: 1_000)
        let received = sent.addingTimeInterval(2)
        let response = HTTPResponse(
            headers: Headers(["Date": "Thu, 01 Jan 1970 00:16:45 GMT"]), // 1005 seconds
            body: .noStream,
            statusCode: .ok
        )
        let skew = ClockSkewCorrection.candidateSkew(
            timeRequestSent: sent,
            timeResponseReceived: received,
            response: response
        )
        XCTAssertEqual(skew, 3.0)
    }

    func test_candidateSkew_isNilForUnparseableDate() {
        let sent = Date(timeIntervalSince1970: 1_000)
        let response = HTTPResponse(headers: Headers(["Date": "not a date"]), body: .noStream, statusCode: .ok)
        XCTAssertNil(ClockSkewCorrection.candidateSkew(
            timeRequestSent: sent,
            timeResponseReceived: sent.addingTimeInterval(1),
            response: response
        ))
    }

    func test_candidateSkew_isDiscardedOnlyWhenRequestExceedsMaxTrustedDuration() {
        let sent = Date(timeIntervalSince1970: 10_000)
        let response = HTTPResponse(
            headers: Headers(["Date": "Thu, 01 Jan 1970 02:46:40 GMT"]),
            body: .noStream,
            statusCode: .ok
        )
        XCTAssertNotNil(ClockSkewCorrection.candidateSkew(
            timeRequestSent: sent,
            timeResponseReceived: sent.addingTimeInterval(15 * 60),
            response: response
        ))
        XCTAssertNil(ClockSkewCorrection.candidateSkew(
            timeRequestSent: sent,
            timeResponseReceived: sent.addingTimeInterval(15 * 60 + 1),
            response: response
        ))
    }

    func test_candidateSkew_isDiscardedWheneverAgeHeaderIsPresent_evenIfEmpty() {
        let sent = Date(timeIntervalSince1970: 1_000)
        for age in ["17280", "0", ""] {
            let response = HTTPResponse(
                headers: Headers(["Date": "Thu, 01 Jan 1970 00:16:45 GMT", "Age": age]),
                body: .noStream,
                statusCode: .ok
            )
            XCTAssertNil(
                ClockSkewCorrection.candidateSkew(
                    timeRequestSent: sent,
                    timeResponseReceived: sent.addingTimeInterval(2),
                    response: response
                ),
                "Age: \"\(age)\" must discard the candidate"
            )
        }
    }

    func test_presignRequest_signsWithTheClientsLearnedSkew() async throws {
        let clientSkew = ClientSkew(300)
        let attempts = try [
            attempt(send: "2026-01-01T00:00:00Z", receive: "2026-01-01T00:00:01Z", date: "Thu, 01 Jan 2026 00:05:01 GMT")
        ]
        let recorder = SigningTimeRecorder(attempts: attempts)
        let builder = makeBuilder(
            attempts: attempts,
            executeRequest: ScriptedExecuteRequest(attempts: attempts),
            recorder: recorder,
            maxAttempts: Self.defaultMaxAttempts
        ).clientSkew(clientSkew)

        _ = try await builder.build().presignRequest(input: TestInput())

        XCTAssertEqual(recorder.signingTimes, [attempts[0].clientTimeAtSend.addingTimeInterval(300)])
    }

    func test_presignRequest_withoutClientSkew_signsWithTheLocalClock() async throws {
        let attempts = try [
            attempt(send: "2026-01-01T00:00:00Z", receive: "2026-01-01T00:00:01Z", date: "Thu, 01 Jan 2026 00:05:01 GMT")
        ]
        let recorder = SigningTimeRecorder(attempts: attempts)
        let builder = makeBuilder(
            attempts: attempts,
            executeRequest: ScriptedExecuteRequest(attempts: attempts),
            recorder: recorder,
            maxAttempts: Self.defaultMaxAttempts
        ).clientSkew(nil)

        _ = try await builder.build().presignRequest(input: TestInput())

        XCTAssertEqual(recorder.signingTimes, [attempts[0].clientTimeAtSend])
    }

    func test_signerMiddleware_passesAttemptSkewToSigner() async throws {
        let signer = CapturingSigner()
        let context = ContextBuilder()
            .withSelectedAuthScheme(value: SelectedAuthScheme(
                schemeID: "mock",
                identity: MockIdentity(),
                signingProperties: Attributes(),
                signer: signer
            ))
            .build()
        context.attemptClockSkew = -42.5

        _ = try await SignerMiddleware<TestOutput>().apply(
            request: HTTPRequest(method: .get, endpoint: Endpoint(uri: URIBuilder().build())),
            selectedAuthScheme: context.selectedAuthScheme,
            attributes: context
        )

        XCTAssertEqual(signer.clockSkew, -42.5)
    }

    func test_signerMiddleware_withoutAttemptSkew_doesNotSetClockSkew() async throws {
        let signer = CapturingSigner()
        let context = ContextBuilder()
            .withSelectedAuthScheme(value: SelectedAuthScheme(
                schemeID: "mock",
                identity: MockIdentity(),
                signingProperties: Attributes(),
                signer: signer
            ))
            .build()

        _ = try await SignerMiddleware<TestOutput>().apply(
            request: HTTPRequest(method: .get, endpoint: Endpoint(uri: URIBuilder().build())),
            selectedAuthScheme: context.selectedAuthScheme,
            attributes: context
        )

        XCTAssertNil(signer.clockSkew)
    }

    // MARK: - Helpers

    private struct MockIdentity: Identity {
        var expiration: Date? { nil }
        var properties: Attributes { Attributes() }
    }

    private final class CapturingSigner: Signer, @unchecked Sendable {
        private(set) var clockSkew: TimeInterval?

        func signRequest<IdentityT: Identity>(
            requestBuilder: HTTPRequestBuilder,
            identity: IdentityT,
            signingProperties: Attributes
        ) async throws -> HTTPRequestBuilder {
            clockSkew = signingProperties.get(key: SigningPropertyKeys.clockSkew)
            return requestBuilder
        }
    }

    private func loadVectors() throws -> Vectors {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "clock-skew-test-cases", withExtension: "json"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Vectors.self, from: Data(contentsOf: url))
    }

    private func attempt(send: String, receive: String, date: String) throws -> Attempt {
        let formatter = ISO8601DateFormatter()
        return Attempt(
            clientTimeAtSend: try XCTUnwrap(formatter.date(from: send)),
            clientTimeAtReceive: try XCTUnwrap(formatter.date(from: receive)),
            expectedSigningTime: try XCTUnwrap(formatter.date(from: send)),
            response: Response(statusCode: 200, headers: ["Date": date], errorCode: nil)
        )
    }

    @discardableResult
    private func runOne(attempts: [Attempt], clientSkew: ClientSkew) async throws -> SigningTimeRecorder {
        let executeRequest = ScriptedExecuteRequest(attempts: attempts)
        let recorder = SigningTimeRecorder(attempts: attempts)
        let builder = makeBuilder(
            attempts: attempts,
            executeRequest: executeRequest,
            recorder: recorder,
            maxAttempts: Self.defaultMaxAttempts
        ).clientSkew(clientSkew)
        _ = try await builder.build().execute(input: TestInput())
        return recorder
    }

    private func run(_ operation: Operation, clientSkew: ClientSkew, label: String) async throws {
        let executeRequest = ScriptedExecuteRequest(attempts: operation.attempts)
        let recorder = SigningTimeRecorder(attempts: operation.attempts)
        let builder = makeBuilder(
            attempts: operation.attempts,
            executeRequest: executeRequest,
            recorder: recorder,
            maxAttempts: operation.maxAttempts ?? Self.defaultMaxAttempts
        ).clientSkew(clientSkew)

        var outcome = "success"
        do {
            _ = try await builder.build().execute(input: TestInput())
        } catch {
            outcome = "error"
        }

        XCTAssertEqual(outcome, operation.expectedOutcome, "\(label): outcome")
        XCTAssertEqual(executeRequest.requestCount, operation.attempts.count, "\(label): attempt count")
        XCTAssertEqual(
            recorder.signingTimes,
            operation.attempts.map(\.expectedSigningTime),
            "\(label): signing times"
        )
        XCTAssertEqual(clientSkew.value, TimeInterval(operation.expectedClientSkew), "\(label): ClientSkew")
    }

    private func makeBuilder(
        attempts: [Attempt],
        executeRequest: ScriptedExecuteRequest,
        recorder: SigningTimeRecorder,
        maxAttempts: Int,
        host: String = "localhost"
    ) -> OrchestratorBuilder<TestInput, TestOutput, HTTPRequest, HTTPResponse> {
        let clock = ScriptedClock(attempts: attempts)
        var metricsAttributes = Attributes()
        metricsAttributes.set(key: OrchestratorMetricsAttributesKeys.service, value: "Service")
        metricsAttributes.set(key: OrchestratorMetricsAttributesKeys.method, value: "Method")

        let builder = OrchestratorBuilder<TestInput, TestOutput, HTTPRequest, HTTPResponse>()
            .attributes(ContextBuilder().withMethod(value: .get).withPath(value: "/").withOperation(value: "Test").build())
            .serialize({ _, builder, _ in
                builder.withMethod(.get).withPath("/").withHost(host).withBody(.noStream)
            })
            .deserialize({ response, _ in
                guard (200..<300).contains(response.statusCode.rawValue) else {
                    let code = response.headers.value(for: "x-test-error-code")
                    throw TestServiceError(typeName: code)
                }
                return TestOutput()
            })
            .retryStrategy(DefaultRetryStrategy(options: RetryStrategyOptions(
                backoffStrategy: ImmediateBackoffStrategy(),
                maxRetriesBase: maxAttempts - 1
            )))
            .retryErrorInfoProvider({ _ in nil })
            .clockSkewErrorClassifier({ error in
                guard let code = (error as? ServiceError)?.typeName else { return false }
                return Self.clockSkewCodes.contains(code)
            })
            .selectAuthScheme({ _ in SelectNoAuthScheme.noAuthScheme })
            .applyEndpoint({ request, _, _ in request })
            .applySigner({ request, _, attributes in
                recorder.record(attributes: attributes)
                return request
            })
            .telemetry(OrchestratorTelemetry(
                telemetryProvider: DefaultTelemetry.provider,
                metricsAttributes: metricsAttributes
            ))
            .executeRequest(executeRequest)
        builder.now = { clock.now() }
        return builder
    }
}
