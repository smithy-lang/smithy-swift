//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import struct Foundation.Data
import struct SmithyEventStreamsAPI.Message
import class SmithyHTTPAPI.HTTPRequest
import class SmithyHTTPAPI.HTTPResponse

/// Utilities that were used by tests generated from the Smithy `eventStreamTests` trait.
///
/// Kept for source compatibility.  Each member forwards to the matching helper on `EventStreamProtocolTestSuite`.
@available(*, deprecated, message: "Conform the test suite to EventStreamProtocolTestSuite & use its helpers instead.")
public enum EventStreamTestUtil {

    private struct Suite: EventStreamProtocolTestSuite {}

    /// The media type used for event stream HTTP bodies.
    public static let eventStreamMediaType = "application/vnd.amazon.eventstream"

    public static func stream<Event: Sendable>(_ events: [Event]) -> AsyncThrowingStream<Event, any Error> {
        Suite().stream(events)
    }

    public static func stream<Event: Sendable>(
        _ events: [Event],
        finishingWith error: (any Error)?
    ) -> AsyncThrowingStream<Event, any Error> {
        Suite().stream(events, finishingWith: error)
    }

    public static func captureRequest(_ operation: () async throws -> Void) async throws -> HTTPRequest {
        try await Suite().captureRequest(operation)
    }

    public static func messages(in request: HTTPRequest) async throws -> [Message] {
        try await Suite().messages(in: request)
    }

    public static func messages(from data: Data) throws -> [Message] {
        try Suite().messages(from: data)
    }

    public static func encode(_ messages: [Message]) throws -> Data {
        try Suite().encode(messages)
    }

    public static func httpResponse(statusCode: Int, headers: [String: String], body: Data) throws -> HTTPResponse {
        try Suite().httpResponse(statusCode: statusCode, headers: headers, body: body)
    }

    public static func events<Event>(_ stream: AsyncThrowingStream<Event, any Error>?) async throws -> [Event] {
        try await Suite().events(stream)
    }

    public static func sdkError(from body: () async throws -> Void) async throws -> (any Error)? {
        try await Suite().sdkError(from: body)
    }

    public static func payload(_ actual: Data, matches expected: Data, mediaType: String?) throws -> Bool {
        try Suite().payload(actual, matches: expected, mediaType: mediaType)
    }

    /// Determines whether the request includes the passed query item.
    /// - Parameters:
    ///   - request: The request to be checked.
    ///   - queryItem: The query item, in `name=value` or `name` form.
    /// - Returns: `true` if the query item is present, `false` otherwise.
    public static func request(_ request: HTTPRequest, hasQueryItem queryItem: String) -> Bool {
        let components = queryItem.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        let name = String(components[0])
        let value = components.count > 1 ? String(components[1]) : nil
        return (request.queryItems ?? []).contains { $0.name == name && $0.value == value }
    }

    /// Determines whether the request includes a query item with the passed name.
    public static func request(_ request: HTTPRequest, hasQueryItemNamed name: String) -> Bool {
        (request.queryItems ?? []).contains { $0.name == name }
    }
}
