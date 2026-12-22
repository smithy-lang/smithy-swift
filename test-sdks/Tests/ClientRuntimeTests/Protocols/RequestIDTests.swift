//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import ClientRuntime
import SmithyHTTPAPI
import XCTest

final class RequestIDTests: XCTestCase {

    // MARK: - HTTPResponse

    func test_requestID_itReadsOnlyTheAmzRequestIDHeader() {
        XCTAssertEqual(response(["x-amz-request-id": "abc"]).requestID, "abc")
        XCTAssertNil(response(["x-amzn-RequestId": "def"]).requestID)
    }

    func test_requestIDFromHeaders_itReadsTheAmzRequestIDHeader() {
        XCTAssertEqual(response(["x-amz-request-id": "abc"]).requestIDFromHeaders, "abc")
    }

    func test_requestIDFromHeaders_itFallsBackToTheAmznRequestIdHeader() {
        XCTAssertEqual(response(["x-amzn-RequestId": "def"]).requestIDFromHeaders, "def")
        XCTAssertEqual(response(["X-Amzn-Requestid": "ghi"]).requestIDFromHeaders, "ghi")
    }

    func test_requestIDFromHeaders_itPrefersTheAmzRequestIDHeader() {
        XCTAssertEqual(response(["x-amzn-RequestId": "def", "x-amz-request-id": "abc"]).requestIDFromHeaders, "abc")
    }

    func test_requestIDFromHeaders_itIsNilWithoutARequestIDHeader() {
        XCTAssertNil(response(["x-other": "x"]).requestIDFromHeaders)
    }

    // MARK: - ModeledError

    func test_modeledError_aStoredRequestIDCanBeSetThroughAnExistential() {
        var error: any ModeledError & ServiceError & HTTPError & Error = GeneratedStyleError()

        error.requestID = "abc"

        XCTAssertEqual(error.requestID, "abc")
        XCTAssertEqual((error as? GeneratedStyleError)?.requestID, "abc")
        XCTAssertEqual(((error as Error) as? any ModeledError)?.requestID, "abc")
    }

    // MARK: - UnknownHTTPServiceError

    func test_unknownHTTPServiceError_itStoresThePassedRequestID() {
        let error = UnknownHTTPServiceError(
            httpResponse: response(["x-amzn-RequestId": "header-id"]),
            message: nil,
            typeName: nil,
            requestID: "body-id"
        )

        XCTAssertEqual(error.requestID, "body-id")
    }

    func test_unknownHTTPServiceError_itsRequestIDDefaultsToNil() {
        let error = UnknownHTTPServiceError(httpResponse: response(["x-amzn-RequestId": "header-id"]))

        XCTAssertNil(error.requestID)
    }

    // MARK: - Private methods

    private func response(_ headers: [String: String]) -> HTTPResponse {
        HTTPResponse(headers: Headers(headers), body: .noStream, statusCode: .badRequest)
    }
}

/// An error declared the way codegen declares a modeled error, with a stored request ID.
private struct GeneratedStyleError: ModeledError, ServiceError, HTTPError, Error {
    static var typeName: String { "GeneratedStyleError" }
    static var fault: ErrorFault { .client }
    static var isRetryable: Bool { false }
    static var isThrottling: Bool { false }
    var message: String?
    var httpResponse = HTTPResponse(body: .noStream, statusCode: .badRequest)
    var requestID: String?
}
