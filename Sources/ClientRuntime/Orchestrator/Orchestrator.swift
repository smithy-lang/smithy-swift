//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

#if canImport(Darwin)
// swiftlint:disable:next unused_import
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import struct Foundation.Date
import struct Foundation.TimeInterval
import struct Smithy.AttributeKey
import struct Smithy.Attributes
import enum Smithy.ClientError
import class Smithy.Context
import protocol Smithy.RequestMessage
import protocol Smithy.ResponseMessage
import SmithyHTTPAPI
import SmithyHTTPAuthAPI
import enum SmithyRetriesAPI.RetryError
import struct SmithyRetriesAPI.RetryErrorInfo
import protocol SmithyRetriesAPI.RetryStrategy

#if os(FreeBSD)
private let telemetryClock: clockid_t = CLOCK_MONOTONIC
#else
private let telemetryClock: clockid_t = CLOCK_MONOTONIC_RAW
#endif

/// Orchestrates operation execution
///
/// Execution performs the following steps in order:
/// 1. Interceptor.readBeforeExecution
/// 2. Interceptor.modifyBeforeSerialization
/// 3. Interceptor.readBeforeSerialization
/// 4. Serialize InputType into RequestType
/// 5. Interceptor.readAfterSerialization
/// 6. Interceptor.modifyBeforeRetryLoop
/// 7. If a RetryStrategy is present:
///     a. RetryStrategy.acquireInitialRetryToken
///     b. Copy the request (as it will be modified by subsequent steps, and we need to preserve it for retries)
///     c. Interceptor.readBeforeAttempt
///     d. Select the auth scheme
///     e. Apply the endpoint to the request
///     f. Interceptor.modifyBeforeSigning
///     g. Interceptor.readBeforeSigning
///     h. Sign the request
///     i. Interceptor.readAfterSigning
///     j. Interceptor.modifyBeforeTransmit
///     k. Interceptor.readBeforeTransmit
///     l. Send the request and receive the response
///     m. Interceptor.readAfterTransmit
///     n. Interceptor.modifyBeforeDeserialization
///     o. Interceptor.readBeforeDeserialization
///     p. Deserialize ResponseType into OutputType
///     q. Interceptor.readAfterDeserialization
///     r. Interceptor.modifyBeforeAttemptCompletion
///     s. Interceptor.readAfterAttempt
/// 8. If there was an error, try RetryStrategy.refreshTokenForRetry. If the token is refreshed, go to 7c
/// 9. RetryStrategy.recordSuccess
/// 10. Interceptor.modifyBeforeCompletion
/// 11. Interceptor.readAfterExecution
/// 12. If there was an error, throw it. Otherwise return the operation output
///
/// Error behavior works as follows:
/// - If any Interceptors fail, the last error is stored and the rest are logged, meaning the last error that occurred will be thrown
/// - If the service response is deserialized as a modeled error, it is stored as an error
/// - If an error occurs in steps 1 - 7b, store the error and go straight to 10
/// - If an error occurs in steps 7c - 7q, store the error and go straight to 7r
/// - If an error occurs in step 7r, store the error and go to 7s
/// - If an error occurs in step 7s, store the error and go to 8
/// - If an error occurs in step 10, store the error and go to 11
/// - If an error occurs in step 11, store the error and go to 12
public struct Orchestrator<
    InputType,
    OutputType,
    RequestType: RequestMessage,
    ResponseType: ResponseMessage
> {
    internal typealias InterceptorContextType = DefaultInterceptorContext<
        InputType, OutputType, RequestType, ResponseType
    >

    private let interceptors: Interceptors<InputType, OutputType, RequestType, ResponseType>
    private let attributes: Context
    private let serialize: (InputType, RequestType.RequestBuilderType, Context) throws -> Void
    private let deserialize: (ResponseType, Context) async throws -> OutputType
    private let retryStrategy: (any RetryStrategy)?
    private let retryErrorInfoProvider: (Error) -> RetryErrorInfo?
    private let longPollingBackoffProvider: ((Context, RetryErrorInfo, Int) async -> TimeInterval?)?
    private let clientSkew: ClientSkew?
    private let legacyClockSkewProvider: (@Sendable (RequestType, ResponseType, Error, TimeInterval?) -> TimeInterval?)?
    private let clockSkewErrorClassifier: ClockSkewErrorClassifier
    private let now: @Sendable () -> Date
    private let telemetry: OrchestratorTelemetry
    private let selectAuthScheme: SelectAuthScheme
    private let applyEndpoint: any ApplyEndpoint<RequestType>
    private let applySigner: any ApplySigner<RequestType>
    private let executeRequest: any ExecuteRequest<RequestType, ResponseType>

    internal init(builder: OrchestratorBuilder<InputType, OutputType, RequestType, ResponseType>) {
        self.interceptors = builder.interceptors
        self.attributes = builder.attributes
        self.serialize = builder.serialize
        self.deserialize = builder.deserialize!
        self.retryStrategy = builder.retryStrategy
        self.telemetry = builder.telemetry!
        self.longPollingBackoffProvider = builder.longPollingBackoffProvider

        if let retryErrorInfoProvider = builder.retryErrorInfoProvider {
            self.retryErrorInfoProvider = retryErrorInfoProvider
        } else {
            self.retryErrorInfoProvider = { _ in nil }
        }

        // A legacy provider replaces the built-in clock skew correction.
        self.legacyClockSkewProvider = builder.legacyClockSkewProvider
        self.clientSkew = builder.legacyClockSkewProvider == nil ? builder.clientSkew : nil
        self.clockSkewErrorClassifier = builder.clockSkewErrorClassifier ?? DefaultClockSkewErrorClassifier.classifier()
        self.now = builder.now

        if let selectAuthScheme = builder.selectAuthScheme {
            self.selectAuthScheme = selectAuthScheme
        } else {
            self.selectAuthScheme = WrappedSelectAuthScheme { _ in nil }
        }

        if let applyEndpoint = builder.applyEndpoint {
            self.applyEndpoint = applyEndpoint
        } else {
            self.applyEndpoint = WrappedApplyEndpoint { request, _, _ in request }
        }

        if let applySigner = builder.applySigner {
            self.applySigner = applySigner
        } else {
            self.applySigner = WrappedApplySigner { request, _, _ in request }
        }

        self.executeRequest = builder.executeRequest!
    }

    /// Executes the operation until just before the request would be sent, and returns the request.
    ///
    /// Unlike execute, there's no specific error behavior here. Errors are thrown from where they
    /// occur (although interceptors still throw the last error, and log the rest).
    ///
    /// - Parameter input: Operation input
    /// - Returns: Presigned request
    public func presignRequest(input: InputType) async throws -> RequestType {
        let context = DefaultInterceptorContext<InputType, OutputType, RequestType, ResponseType>(
            input: input,
            attributes: attributes
        )

        try await interceptors.readBeforeExecution(context: context)
        try await interceptors.modifyBeforeSerialization(context: context)
        try await interceptors.readBeforeSerialization(context: context)

        let finalizedInput = context.getInput()
        let builder = RequestType.RequestBuilderType()
        try serialize(finalizedInput, builder, context.getAttributes())
        context.updateRequest(updated: builder.build())

        try await interceptors.readAfterSerialization(context: context)
        try await interceptors.modifyBeforeRetryLoop(context: context)
        try await interceptors.readBeforeAttempt(context: context)

        // The presigned request is signed with the client's current skew, as an executed operation would be.
        context.getAttributes().attemptClockSkew = clientSkew?.value

        let selectedAuthScheme = try await selectAuthScheme.select(attributes: context.getAttributes())
        let withEndpoint = try await applyEndpoint.apply(
            request: context.getRequest(),
            selectedAuthScheme: selectedAuthScheme,
            attributes: context.getAttributes()
        )
        context.updateRequest(updated: withEndpoint)

        try await interceptors.modifyBeforeSigning(context: context)
        try await interceptors.readBeforeSigning(context: context)

        // The endpoint resolver may have refined selectedAuthScheme
        // (signingName, signingRegion). Prefer the refined version.
        let signingScheme = context.getAttributes().selectedAuthScheme ?? selectedAuthScheme
        await applyLegacyClockSkew(context: context)
        let signed = try await applySigner.apply(
            request: context.getRequest(),
            selectedAuthScheme: signingScheme,
            attributes: context.getAttributes()
        )
        context.updateRequest(updated: signed)

        try await interceptors.readAfterSigning(context: context)
        try await interceptors.modifyBeforeTransmit(context: context)
        try await interceptors.readBeforeTransmit(context: context)
        return context.getRequest()
    }

    /// Executes the operation.
    ///
    /// - Parameter input: Operation input
    /// - Returns: Operation output
    public func execute(input: InputType) async throws -> OutputType {
        let telemetryContext = telemetry.contextManager.current()
        let tracer = telemetry.tracerProvider.getTracer(
            scope: telemetry.tracerScope
        )

        // DURATION - smithy.client.call.duration
        do {
            let span = tracer.createSpan(
                name: telemetry.spanName,
                initialAttributes: telemetry.spanAttributes,
                spanKind: SpanKind.internal,
                parentContext: telemetryContext)
            let callStart = Date().timeIntervalSinceReferenceDate
            defer {
                telemetry.rpcCallDuration.record(
                    value: Date().timeIntervalSinceReferenceDate - callStart,
                    attributes: telemetry.metricsAttributes,
                    context: telemetryContext)
                span.end()
            }
            let context = DefaultInterceptorContext<InputType, OutputType, RequestType, ResponseType>(
                input: input,
                attributes: attributes
            )

            do {
                try await interceptors.readBeforeExecution(context: context)
                try await interceptors.modifyBeforeSerialization(context: context)
                try await interceptors.readBeforeSerialization(context: context)

                let finalizedInput = context.getInput()
                let builder = RequestType.RequestBuilderType()

                // START - smithy.client.call.serialization_duration
                var startTimespec = timespec()
                var endTimespec = timespec()
                clock_gettime(telemetryClock, &startTimespec)
                try serialize(finalizedInput, builder, context.getAttributes())
                clock_gettime(telemetryClock, &endTimespec)
                telemetry.serializationDuration.record(
                    value: timeInterval(startTimespec: startTimespec, endTimespec: endTimespec),
                    attributes: telemetry.metricsAttributes,
                    context: telemetryContext)
                // END - smithy.client.call.serialization_duration
                context.updateRequest(updated: builder.build())

                try await interceptors.readAfterSerialization(context: context)
                try await interceptors.modifyBeforeRetryLoop(context: context)

                // AttemptSkew is scoped to this operation's attempts and seeded from ClientSkew
                context.getAttributes().attemptClockSkew = clientSkew?.value

                // Skip retries if a strategy wasn't provided
                if let retryStrategy = self.retryStrategy {
                    try await enterRetryLoop(context: context, strategy: retryStrategy)
                } else {
                    await attempt(context: context, attemptCount: 1)
                }
            } catch let error {
                context.setResult(result: .failure(error))
            }

            return try await startCompletion(context: context)
        }
    }

    private func enterRetryLoop(context: InterceptorContextType, strategy: some RetryStrategy) async throws {
        let partitionId = try getPartitionId(context: context)
        let token = try await strategy.acquireInitialRetryToken(tokenScope: partitionId)
        await startAttempt(context: context, strategy: strategy, token: token, attemptCount: 1)
    }

    private func getPartitionId(context: InterceptorContextType) throws -> String {
        if let customId = context.getAttributes().partitionID, !customId.isEmpty {
            return customId
        } else if !context.getRequest().host.isEmpty {
            return context.getRequest().host
        } else {
            throw ClientError.unknownError("Retry partition ID could not be determined")
        }
    }

    private func startAttempt<S: RetryStrategy>(
        context: InterceptorContextType,
        strategy: S,
        token: S.Token,
        attemptCount: Int
    ) async {
        let copiedRequest = context.getRequest().toBuilder().build()
        let attemptSkew = context.getAttributes().attemptClockSkew ?? 0.0

        let candidateSkew = await attempt(context: context, attemptCount: attemptCount)

        do {
            _ = try context.getOutput()
            await strategy.recordSuccess(token: token)
        } catch {
            // A clock skew error is retried when the signing time was off from the service's clock by more
            // than the detection threshold. The signing time was off by `attemptSkew - candidateSkew`.
            var clockSkewErrorInfo: RetryErrorInfo?
            if let legacyClockSkewProvider {
                if await legacyClockSkewDidChange(context: context, error: error, provider: legacyClockSkewProvider) {
                    clockSkewErrorInfo = .clockSkewErrorInfo
                }
            } else if let candidateSkew,
                      clockSkewErrorClassifier(error),
                      abs(attemptSkew - candidateSkew) > ClockSkewCorrection.detectionThreshold {
                clockSkewErrorInfo = .clockSkewErrorInfo
            }

            // If the error is a clock skew error, retry on that
            // Else get errorInfo on the error
            guard let errorInfo = clockSkewErrorInfo ?? retryErrorInfoProvider(error) else { return }

            // If the body is a nonseekable stream, we also can't retry
            do {
                guard try readyBodyForRetry(request: copiedRequest) else { return }
            } catch {
                return
            }

            // When refreshing fails it throws, indicating we're done retrying
            do {
                try await strategy.refreshRetryTokenForRetry(tokenToRenew: token, errorInfo: errorInfo)
            } catch {
                // Long-polling operations back off when the token bucket is empty, but not when
                // max attempts is reached — at that point the operation is done and shouldn't sleep.
                let isMaxAttempts = (error as? RetryError) == .maxAttemptsReached
                if !isMaxAttempts,
                   let provider = longPollingBackoffProvider,
                   let delay = await provider(context.getAttributes(), errorInfo, attemptCount) {
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000.0))
                }
                return
            }

            context.updateRequest(updated: copiedRequest)
            await startAttempt(context: context, strategy: strategy, token: token, attemptCount: attemptCount + 1)
        }
    }

    /// Readies the body for retry, and indicates whether the request body may be safely used in a retry.
    /// - Parameter request: The request to be retried.
    /// - Returns: `true` if the body of the request is safe to retry, `false` otherwise.  In general, a request body is retriable if it is not a stream, or
    ///   if the stream is seekable and successfully seeks to the start position / offset zero.
    private func readyBodyForRetry(request: RequestType) throws -> Bool {
        switch request.body {
        case .stream(let stream):
            guard stream.isSeekable else { return false }
            do {
                try stream.seek(toOffset: 0)
                return true
            } catch {
                return false
            }
        case .data, .noStream:
            return true
        }
    }

    /// Runs one attempt.
    /// - Returns: The skew measured from this attempt's response, or `nil` if there is none.
    @discardableResult
    // swiftlint:disable:next function_body_length
    private func attempt(context: InterceptorContextType, attemptCount: Int) async -> TimeInterval? {
        var candidateSkew: TimeInterval?
        // If anything in here fails, the attempt short-circuits and we go to modifyBeforeAttemptCompletion,
        // with the thrown error in context.result
        let telemetryContext = telemetry.contextManager.current()
        let tracer = telemetry.tracerProvider.getTracer(
            scope: telemetry.tracerScope
        )

        // TICK - smithy.client.call.attempts
        telemetry.rpcAttempts.add(
            value: 1,
            attributes: telemetry.metricsAttributes,
            context: telemetryContext
        )

        // DURATION - smithy.client.call.attempt_duration
        do {
            let span = tracer.createSpan(
                name: "Attempt-\(attemptCount)",
                initialAttributes: telemetry.spanAttributes,
                spanKind: SpanKind.internal,
                parentContext: telemetryContext)
            let attemptStart = Date().timeIntervalSinceReferenceDate
            defer {
                telemetry.rpcAttemptDuration.record(
                    value: Date().timeIntervalSinceReferenceDate - attemptStart,
                    attributes: telemetry.metricsAttributes,
                    context: telemetryContext)
                span.end()
            }
            do {
                try await interceptors.readBeforeAttempt(context: context)

                // START - smithy.client.call.auth.resolve_identity_duration
                let identityStart = Date().timeIntervalSinceReferenceDate
                let selectedAuthScheme = try await selectAuthScheme.select(attributes: context.getAttributes())
                if selectedAuthScheme == nil {
                    throw ClientError.authError("auth scheme could not be selected")
                }
                var authSchemeAttributes = telemetry.metricsAttributes
                authSchemeAttributes.set(
                    key: AttributeKey<String>(name: "auth.scheme_id"),
                    value: selectedAuthScheme!.schemeID)
                telemetry.resolveIdentityDuration.record(
                    value: Date().timeIntervalSinceReferenceDate - identityStart,
                    attributes: authSchemeAttributes,
                    context: telemetryContext
                )
                // END - smithy.client.call.auth.resolve_identity_duration

                // START - smithy.client.call.resolve_endpoint_duration
                let endpointStart = Date().timeIntervalSinceReferenceDate
                let withEndpoint = try await applyEndpoint.apply(
                    request: context.getRequest(),
                    selectedAuthScheme: selectedAuthScheme,
                    attributes: context.getAttributes()
                )
                telemetry.resolveEndpointDuration.record(
                    value: Date().timeIntervalSinceReferenceDate - endpointStart,
                    attributes: telemetry.metricsAttributes,
                    context: telemetryContext
                )
                // END - smithy.client.call.resolve_endpoint_duration

                context.updateRequest(updated: withEndpoint)

                try await interceptors.modifyBeforeSigning(context: context)
                try await interceptors.readBeforeSigning(context: context)

                // The endpoint resolver may have refined selectedAuthScheme
                // (signingName, signingRegion). Prefer the refined version.
                let signingScheme = context.getAttributes().selectedAuthScheme ?? selectedAuthScheme
                await applyLegacyClockSkew(context: context)
                // START - smithy.client.call.auth.signing_duration
                let signingStart = Date().timeIntervalSinceReferenceDate
                let signed = try await applySigner.apply(
                    request: context.getRequest(),
                    selectedAuthScheme: signingScheme,
                    attributes: context.getAttributes()
                )
                telemetry.signingDuration.record(
                    value: Date().timeIntervalSinceReferenceDate - signingStart,
                    attributes: authSchemeAttributes,
                    context: telemetryContext
                )
                // END - smithy.client.call.auth.signing_duration

                context.updateRequest(updated: signed)

                try await interceptors.readAfterSigning(context: context)
                try await interceptors.modifyBeforeTransmit(context: context)
                try await interceptors.readBeforeTransmit(context: context)

                let timeRequestSent = now()
                let response = try await executeRequest.execute(
                    request: context.getRequest(),
                    attributes: context.getAttributes()
                )
                let timeResponseReceived = now()
                context.updateResponse(updated: response)
                candidateSkew = recordClockSkew(
                    timeRequestSent: timeRequestSent,
                    timeResponseReceived: timeResponseReceived,
                    response: response,
                    attributes: context.getAttributes()
                )

                try await interceptors.readAfterTransmit(context: context)
                try await interceptors.modifyBeforeDeserialization(context: context)
                try await interceptors.readBeforeDeserialization(context: context)

                // START - smithy.client.call.deserialization_duration
                var startTimespec = timespec()
                var endTimespec = timespec()
                clock_gettime(telemetryClock, &startTimespec)
                let output = try await deserialize(context.getResponse(), context.getAttributes())
                clock_gettime(telemetryClock, &endTimespec)
                telemetry.deserializationDuration.record(
                    value: timeInterval(startTimespec: startTimespec, endTimespec: endTimespec),
                    attributes: telemetry.metricsAttributes,
                    context: telemetryContext
                )
                // END - smithy.client.call.deserialization_duration
                context.updateOutput(updated: output)

                try await interceptors.readAfterDeserialization(context: context)
            } catch let error {
                context.setResult(result: .failure(error))
            }

            // If modifyBeforeAttemptCompletion fails, we still want to let readAfterAttempt run
            do {
                try await interceptors.modifyBeforeAttemptCompletion(context: context)
            } catch let error {
                context.setResult(result: .failure(error))
            }
            do {
                try await interceptors.readAfterAttempt(context: context)
            } catch let error {
                context.setResult(result: .failure(error))
            }
        }
        return candidateSkew
    }

    /// Legacy behavior: signs with the skew stored for the request's host, if a legacy provider is set.
    private func applyLegacyClockSkew(context: InterceptorContextType) async {
        guard legacyClockSkewProvider != nil else { return }
        let host = context.getRequest().host
        context.getAttributes().attemptClockSkew = await ClockSkewStore.shared.clockSkew(host: host)
    }

    /// Legacy behavior: stores the provider's skew for the request's host.
    /// - Returns: `true` if the stored skew changed, which the orchestrator treats as a reason to retry.
    private func legacyClockSkewDidChange(
        context: InterceptorContextType,
        error: Error,
        provider: @escaping @Sendable (RequestType, ResponseType, Error, TimeInterval?) -> TimeInterval?
    ) async -> Bool {
        // Clock skew can't be calculated when there is no request/response, so safe-unwrap them
        guard let request = context.getRequest(), let response = context.getResponse() else { return false }
        return await ClockSkewStore.shared.setClockSkew(host: request.host) { @Sendable previous in
            provider(request, response, error, previous)
        }
    }

    /// Records the skew measured from a response as both the operation's `AttemptSkew` and the client's `ClientSkew`.
    ///
    /// Skew is recorded from every response that yields a candidate, whether or not the request succeeded.
    private func recordClockSkew(
        timeRequestSent: Date,
        timeResponseReceived: Date,
        response: ResponseType,
        attributes: Context
    ) -> TimeInterval? {
        guard let clientSkew, let httpResponse = response as? HTTPResponse else { return nil }
        guard let candidate = ClockSkewCorrection.candidateSkew(
            timeRequestSent: timeRequestSent,
            timeResponseReceived: timeResponseReceived,
            response: httpResponse
        ) else { return nil }
        attributes.attemptClockSkew = candidate
        clientSkew.value = candidate
        return candidate
    }

    private func startCompletion(context: InterceptorContextType) async throws -> OutputType {
        // If modifyBeforeCompletion fails, we still want to let readAfterExecution run
        do {
            try await interceptors.modifyBeforeCompletion(context: context)
        } catch let error {
            context.setResult(result: .failure(error))
        }
        do {
            try await interceptors.readAfterExecution(context: context)
        } catch let error {
            context.setResult(result: .failure(error))
        }

        // The last error that occurred, if any, is thrown
        do {
            return try context.getOutput()
        } catch {
            // TICK - smithy.client.call.errors
            telemetry.rpcErrors.add(
                value: 1,
                attributes: telemetry.metricsAttributes,
                context: telemetry.contextManager.current())
            throw error
        }
    }

    private func timeInterval(startTimespec: timespec, endTimespec: timespec) -> TimeInterval {
        let nsec = 1_000_000_000 * (endTimespec.tv_sec - startTimespec.tv_sec) +
            endTimespec.tv_nsec - startTimespec.tv_nsec
        return TimeInterval(nsec) * 1.0E-9
    }
}

private extension RetryErrorInfo {

    /// `RetryErrorInfo` value used to signal that a retry should be performed due to clock skew.
    static var clockSkewErrorInfo: RetryErrorInfo {
        RetryErrorInfo(errorType: .clientError, retryAfterHint: nil, isTimeout: false)
    }
}
