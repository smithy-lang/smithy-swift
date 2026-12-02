//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import struct Foundation.TimeInterval
import protocol Smithy.RequestMessage
import protocol Smithy.ResponseMessage

/// A closure that is called to determine what, if any, correction should be made to the system's clock when signing requests.
///
/// Returns: a `TimeInterval` that represents the correction ("clock skew") that should be applied to the system clock,
/// or `nil` if no correction should be applied.
/// - Parameters:
///   - request: The request that was sent to the server. (Typically this is a `HTTPRequest`)
///   - response: The response that was returned from the server. (Typically this is a `HTTPResponse`)
///   - error: The error that was returned by the server; typically this is a `ServiceError` with an error code that
///   indicates clock skew is or might be the cause of the failed request.
///   - previous: The previously measured clock skew value, or `nil` if none was recorded.
/// - Returns: The calculated clock skew `TimeInterval`, or `nil` if no clock skew adjustment is to be applied.
///
/// When a provider is set on an `OrchestratorBuilder`, the orchestrator uses the legacy behavior: after a failed attempt it stores
/// the provider's result per host, signs later requests to that host with it, and retries if the result differs from the
/// previous value. The provider also replaces the client's built-in clock skew correction.
@available(
    *, deprecated,
    message: "Clock skew correction is built into the client. Setting a provider uses the legacy behavior."
)
public typealias ClockSkewProvider<Request: RequestMessage, Response: ResponseMessage> =
    @Sendable (_ request: Request, _ response: Response, _ error: Error, _ previous: TimeInterval?) -> TimeInterval?
