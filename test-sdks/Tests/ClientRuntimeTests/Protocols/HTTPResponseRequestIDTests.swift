//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import ClientRuntime
import SmithyHTTPAPI
import XCTest

final class HTTPResponseRequestIDTests: XCTestCase {

    // MARK: - HTTPResponse

    func test_requestID_itReadsTheAmzRequestIDHeader() {
        XCTAssertEqual(response(["x-amz-request-id": "abc"]).requestID, "abc")
    }

    func test_requestID_itFallsBackToTheAmznRequestIdHeader() {
        XCTAssertEqual(response(["x-amzn-RequestId": "def"]).requestID, "def")
        XCTAssertEqual(response(["X-Amzn-Requestid": "ghi"]).requestID, "ghi")
    }

    func test_requestID_itPrefersTheAmzRequestIDHeader() {
        XCTAssertEqual(response(["x-amzn-RequestId": "def", "x-amz-request-id": "abc"]).requestID, "abc")
    }

    func test_requestID_itIsNilWithoutARequestIDHeader() {
        XCTAssertNil(response(["x-other": "x"]).requestID)
    }

    // MARK: - HTTPError defaults

    func test_httpError_itDefaultsToTheRequestIDsFromItsHTTPResponse() {
        let error = HeaderOnlyError(httpResponse: response(["x-amzn-RequestId": "abc", "x-amz-id-2": "def"]))

        XCTAssertEqual(error.requestID, "abc")
        XCTAssertEqual(error.requestID2, "def")
        XCTAssertEqual(requestIDs(of: error), ["abc", "def"])
    }

    // MARK: - Errors that store a request ID

    func test_httpError_aStoredRequestIDIsUsedHoweverTheErrorIsAccessed() {
        var error = TestModeledError()
        error.httpResponse = response(["x-amz-request-id": "header-id"])
        error.requestID = "body-id"

        XCTAssertEqual(error.requestID, "body-id")
        XCTAssertEqual((error as any HTTPError).requestID, "body-id")
        XCTAssertEqual(((error as Error) as? any HTTPError)?.requestID, "body-id")
        XCTAssertEqual(requestIDs(of: error).first, "body-id")
    }

    func test_requestIDSettable_itSetsTheRequestIDThroughAnExistential() {
        var error: any ServiceError & HTTPError & Error = TestModeledError()

        if var settable = error as? any ServiceError & RequestIDSettable & Error {
            settable.requestID = "abc"
            error = settable
        }

        XCTAssertEqual(error.requestID, "abc")
        XCTAssertEqual((error as? TestModeledError)?.requestID, "abc")
    }

    func test_modeledError_itsRequestIDCanBeSetByTheCaller() {
        var error = TestModeledError()

        error.requestID = "abc"

        XCTAssertEqual(error.requestID, "abc")
    }

    // MARK: - UnknownHTTPServiceError

    func test_unknownHTTPServiceError_itReadsTheRequestIDFromTheResponseHeaders() {
        let error = UnknownHTTPServiceError(httpResponse: response(["x-amzn-RequestId": "abc", "x-amz-id-2": "def"]))

        XCTAssertEqual(error.requestID, "abc")
        XCTAssertEqual(error.requestID2, "def")
        XCTAssertEqual(requestIDs(of: error), ["abc", "def"])
    }

    func test_unknownHTTPServiceError_itPrefersThePassedRequestID() {
        let error = UnknownHTTPServiceError(
            httpResponse: response(["x-amzn-RequestId": "header-id"]),
            message: nil,
            typeName: nil,
            requestID: "body-id"
        )

        XCTAssertEqual(error.requestID, "body-id")
        XCTAssertEqual((error as any HTTPError).requestID, "body-id")
    }

    func test_unknownHTTPServiceError_itFallsBackToTheHeaderWhenNoRequestIDIsPassed() {
        let error = UnknownHTTPServiceError(httpResponse: response(["x-amzn-RequestId": "header-id"]), requestID: nil)

        XCTAssertEqual(error.requestID, "header-id")
    }

    // MARK: - Private methods

    private func response(_ headers: [String: String]) -> HTTPResponse {
        HTTPResponse(headers: Headers(headers), body: .noStream, statusCode: .badRequest)
    }

    /// Reads the request IDs of an error through a generic constrained to `HTTPError`.
    private func requestIDs<E: HTTPError>(of error: E) -> [String?] {
        [error.requestID, error.requestID2]
    }
}

/// An error that declares no request IDs of its own, so it uses the defaults that `HTTPError` provides.
private struct HeaderOnlyError: ServiceError, HTTPError, Error {
    var typeName: String? { "HeaderOnlyError" }
    var message: String?
    var httpResponse: HTTPResponse
}

/// An error declared the way codegen declares a modeled error, with a stored, settable request ID.
private struct TestModeledError: ServiceError, HTTPError, RequestIDSettable, Error {
    var typeName: String? { "TestModeledError" }
    var message: String?
    var httpResponse = HTTPResponse(body: .noStream, statusCode: .badRequest)
    var requestID: String?
}
