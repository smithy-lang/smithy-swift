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
import enum Smithy.ByteStream
import class Smithy.Context
import struct SmithyHTTPAPI.Headers
import class SmithyHTTPAPI.HTTPResponse
import enum SmithyHTTPAPI.HTTPStatusCode
@_spi(SchemaBasedSerde)
import struct SmithyRestXML.HTTPClientProtocol
@_spi(SchemaBasedSerde)
import RestXMLProtocolTestSDK

/// Tests that the restXml client protocol sets the request ID on the errors it throws.
///
/// The request ID is read from the error response body, where restXml puts it, else from the response headers.
/// See https://smithy.io/2.0/aws/protocols/aws-restxml-protocol.html#operation-error-serialization
final class HTTPClientProtocolErrorRequestIDTests: XCTestCase {

    func test_modeledError_requestIDIsReadFromTheBody() async {
        let error = await thrownError(
            body: errorBody(code: "InvalidGreeting", requestID: "body-id"),
            headers: ["x-amzn-RequestId": "header-id"]
        )

        XCTAssertEqual((error as? InvalidGreeting)?.requestID, "body-id")
        XCTAssertEqual((error as? any ModeledError)?.requestID, "body-id")
    }

    func test_modeledError_requestIDIsReadFromTheHeadersWhenTheBodyHasNone() async {
        let error = await thrownError(
            body: errorBody(code: "InvalidGreeting", requestID: nil),
            headers: ["x-amzn-RequestId": "header-id"]
        )

        XCTAssertEqual((error as? InvalidGreeting)?.requestID, "header-id")
    }

    func test_modeledError_requestIDIsNilWhenThereIsNone() async {
        let error = await thrownError(body: errorBody(code: "InvalidGreeting", requestID: nil), headers: [:])

        XCTAssertNotNil(error as? InvalidGreeting)
        XCTAssertNil((error as? InvalidGreeting)?.requestID)
    }

    func test_unknownError_requestIDIsReadFromTheBody() async {
        let error = await thrownError(
            body: errorBody(code: "NotModeledError", requestID: "body-id"),
            headers: ["x-amzn-RequestId": "header-id"]
        )

        XCTAssertEqual((error as? UnknownHTTPServiceError)?.typeName, "NotModeledError")
        XCTAssertEqual((error as? UnknownHTTPServiceError)?.requestID, "body-id")
    }

    func test_unknownError_requestIDIsReadFromTheHeadersWhenTheBodyIsNotXML() async {
        let error = await thrownError(body: "<html>Bad gateway", headers: ["x-amzn-RequestId": "header-id"])

        XCTAssertEqual((error as? UnknownHTTPServiceError)?.requestID, "header-id")
    }

    func test_noErrorWrapping_modeledError_requestIDIsReadFromTheBody() async {
        let error = await thrownError(
            body: unwrappedErrorBody(code: "InvalidGreeting", requestID: "body-id"),
            headers: ["x-amz-request-id": "header-id"],
            subject: HTTPClientProtocol(noErrorWrapping: true)
        )

        XCTAssertEqual((error as? InvalidGreeting)?.requestID, "body-id")
    }

    func test_noErrorWrapping_unknownError_requestIDIsReadFromTheBody() async {
        let error = await thrownError(
            body: unwrappedErrorBody(code: "NotModeledError", requestID: "body-id"),
            headers: ["x-amz-request-id": "header-id"],
            subject: HTTPClientProtocol(noErrorWrapping: true)
        )

        XCTAssertEqual((error as? UnknownHTTPServiceError)?.requestID, "body-id")
    }

    func test_noErrorWrapping_modeledError_requestIDIsReadFromTheHeadersWhenTheBodyHasNone() async {
        let error = await thrownError(
            body: unwrappedErrorBody(code: "InvalidGreeting", requestID: nil),
            headers: ["x-amz-request-id": "header-id"],
            subject: HTTPClientProtocol(noErrorWrapping: true)
        )

        XCTAssertEqual((error as? InvalidGreeting)?.requestID, "header-id")
    }

    // A 404 response to a HEAD request, as S3 sends, has no body, so its error code is NotFound.
    func test_noErrorWrapping_notFoundWithNoBody_requestIDIsReadFromTheHeaders() async {
        let error = await thrownError(
            body: "",
            headers: ["x-amz-request-id": "header-id"],
            status: .notFound,
            subject: HTTPClientProtocol(noErrorWrapping: true)
        )

        XCTAssertEqual((error as? UnknownHTTPServiceError)?.typeName, "NotFound")
        XCTAssertEqual((error as? UnknownHTTPServiceError)?.requestID, "header-id")
    }

    // MARK: - Private methods

    private var subject: HTTPClientProtocol { .init() }

    /// Deserializes an error response with the passed body, headers & status, and returns the error thrown.
    private func thrownError(
        body: String,
        headers: [String: String],
        status: HTTPStatusCode = .badRequest,
        subject: HTTPClientProtocol? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async -> Error? {
        let response = HTTPResponse(
            headers: Headers(headers),
            statusCode: status,
            body: .data(Data(body.utf8))
        )
        do {
            let output = try await (subject ?? self.subject).deserializeResponse(
                operation: RestXmlProtocolClient.greetingWithErrorsOperation,
                context: Context(attributes: Attributes()),
                response: response
            )
            XCTFail("Expected an error but got output: \(output)", file: file, line: line)
            return nil
        } catch {
            return error
        }
    }

    /// A restXml error response body, with its `Error` element wrapped in `ErrorResponse`.
    private func errorBody(code: String, requestID: String?) -> String {
        let requestIDElement = requestID.map { "<RequestId>\($0)</RequestId>" } ?? ""
        return """
        <ErrorResponse>
            <Error>
                <Type>Sender</Type>
                <Code>\(code)</Code>
                <Message>Hi</Message>
            </Error>
            \(requestIDElement)
        </ErrorResponse>
        """
    }

    /// A restXml error response body for a service that uses `noErrorWrapping`, i.e. S3.
    private func unwrappedErrorBody(code: String, requestID: String?) -> String {
        let requestIDElement = requestID.map { "<RequestId>\($0)</RequestId>" } ?? ""
        return """
        <Error>
            <Type>Sender</Type>
            <Code>\(code)</Code>
            <Message>Hi</Message>
            \(requestIDElement)
        </Error>
        """
    }
}
