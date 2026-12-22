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
@_spi(SchemaBasedSerde)
import struct SmithyEC2Query.HTTPClientProtocol
@_spi(SchemaBasedSerde)
import EC2QueryProtocolTestSDK

/// Tests that the ec2Query client protocol sets the request ID on the errors it throws.
///
/// The request ID is read from the error response body, where ec2Query puts it, else from the response headers.
/// See https://smithy.io/2.0/aws/protocols/aws-ec2-query-protocol.html#operation-error-serialization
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

    // MARK: - Private methods

    private var subject: HTTPClientProtocol { .init(version: "2020-01-08") }

    /// Deserializes an error response with the passed body & headers, and returns the error thrown.
    private func thrownError(
        body: String,
        headers: [String: String],
        subject: HTTPClientProtocol? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async -> Error? {
        let response = HTTPResponse(
            headers: Headers(headers),
            statusCode: .badRequest,
            body: .data(Data(body.utf8))
        )
        do {
            let output = try await (subject ?? self.subject).deserializeResponse(
                operation: EC2ProtocolClient.greetingWithErrorsOperation,
                context: Context(attributes: Attributes()),
                response: response
            )
            XCTFail("Expected an error but got output: \(output)", file: file, line: line)
            return nil
        } catch {
            return error
        }
    }

    /// An ec2Query error response body.
    private func errorBody(code: String, requestID: String?) -> String {
        let requestIDElement = requestID.map { "<RequestID>\($0)</RequestID>" } ?? ""
        return """
        <Response>
            <Errors>
                <Error>
                    <Code>\(code)</Code>
                    <Message>Hi</Message>
                </Error>
            </Errors>
            \(requestIDElement)
        </Response>
        """
    }
}
