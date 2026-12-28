//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
import protocol ClientRuntime.ModeledError
import struct ClientRuntime.UnknownHTTPServiceError
import struct Foundation.Data
import struct Smithy.Attributes
import class Smithy.Context
@_spi(SchemaBasedSerde)
import struct SmithyAWSJSON.HTTPClientProtocol
import struct SmithyHTTPAPI.Headers
import class SmithyHTTPAPI.HTTPResponse
@_spi(SchemaBasedSerde)
import AWSJSONErrorsTestSDK

/// Tests that the awsJson client protocol sets the request ID on the errors it throws.
///
/// awsJson error responses carry the request ID only in the response headers.
final class HTTPClientProtocolErrorRequestIDTests: XCTestCase {

    func test_modeledError_requestIDIsReadFromTheAmznRequestIdHeader() async {
        let error = await thrownError(type: "InvalidGreeting", headers: ["x-amzn-RequestId": "header-id"])

        XCTAssertEqual((error as? InvalidGreeting)?.requestID, "header-id")
        XCTAssertEqual((error as? any ModeledError)?.requestID, "header-id")
    }

    func test_modeledError_requestIDIsReadFromTheAmzRequestIDHeader() async {
        let error = await thrownError(type: "InvalidGreeting", headers: ["x-amz-request-id": "header-id"])

        XCTAssertEqual((error as? InvalidGreeting)?.requestID, "header-id")
    }

    func test_modeledError_requestIDIsNilWhenThereIsNone() async {
        let error = await thrownError(type: "InvalidGreeting", headers: [:])

        XCTAssertNotNil(error as? InvalidGreeting)
        XCTAssertNil((error as? InvalidGreeting)?.requestID)
    }

    func test_unknownError_requestIDIsReadFromTheHeaders() async {
        let error = await thrownError(type: "NotModeledError", headers: ["x-amzn-RequestId": "header-id"])

        XCTAssertEqual((error as? UnknownHTTPServiceError)?.typeName, "NotModeledError")
        XCTAssertEqual((error as? UnknownHTTPServiceError)?.requestID, "header-id")
    }

    // MARK: - Private methods

    /// Deserializes an error response with the passed error type & headers, and returns the error thrown.
    private func thrownError(
        type: String,
        headers: [String: String],
        file: StaticString = #filePath,
        line: UInt = #line
    ) async -> Error? {
        let body = #"{"__type":"\#(type)","Message":"Hi"}"#
        let response = HTTPResponse(
            headers: Headers(headers),
            statusCode: .badRequest,
            body: .data(Data(body.utf8))
        )
        do {
            let output = try await HTTPClientProtocol(version: .v1_0).deserializeResponse(
                operation: AWSJSONErrorsClient.greetingWithErrorsOperation,
                context: Context(attributes: Attributes()),
                response: response
            )
            XCTFail("Expected an error but got output: \(output)", file: file, line: line)
            return nil
        } catch {
            return error
        }
    }
}
