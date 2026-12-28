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
import struct SmithyHTTPAPI.Headers
import class SmithyHTTPAPI.HTTPResponse
@_spi(SchemaBasedSerde)
import struct SmithyRPCv2CBOR.HTTPClientProtocol
@_spi(SchemaBasedSerde)
import RPCv2CBORErrorsTestSDK

/// Tests that the rpcv2Cbor client protocol sets the request ID on the errors it throws.
///
/// rpcv2Cbor error responses carry the request ID only in the response headers.
final class HTTPClientProtocolErrorRequestIDTests: XCTestCase {

    func test_modeledError_requestIDIsReadFromTheAmznRequestIdHeader() async {
        let error = await thrownError(
            type: "smithy.swift.tests.RPCv2CBORErrors#InvalidGreeting",
            headers: ["x-amzn-RequestId": "header-id"]
        )

        XCTAssertEqual((error as? InvalidGreeting)?.requestID, "header-id")
        XCTAssertEqual((error as? any ModeledError)?.requestID, "header-id")
    }

    func test_modeledError_requestIDIsReadFromTheAmzRequestIDHeader() async {
        let error = await thrownError(
            type: "smithy.swift.tests.RPCv2CBORErrors#InvalidGreeting",
            headers: ["x-amz-request-id": "header-id"]
        )

        XCTAssertEqual((error as? InvalidGreeting)?.requestID, "header-id")
    }

    func test_modeledError_requestIDIsNilWhenThereIsNone() async {
        let error = await thrownError(type: "smithy.swift.tests.RPCv2CBORErrors#InvalidGreeting", headers: [:])

        XCTAssertNotNil(error as? InvalidGreeting)
        XCTAssertNil((error as? InvalidGreeting)?.requestID)
    }

    func test_unknownError_requestIDIsReadFromTheHeaders() async {
        let error = await thrownError(
            type: "smithy.swift.tests.RPCv2CBORErrors#NotModeledError",
            headers: ["x-amzn-RequestId": "header-id"]
        )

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
        let response = HTTPResponse(
            headers: Headers(headers.merging(["smithy-protocol": "rpc-v2-cbor"]) { current, _ in current }),
            statusCode: .badRequest,
            body: .data(cborMap([("__type", type), ("Message", "Hi")]))
        )
        do {
            let output = try await HTTPClientProtocol().deserializeResponse(
                operation: RPCv2CBORErrorsClient.greetingWithErrorsOperation,
                context: Context(attributes: Attributes()),
                response: response
            )
            XCTFail("Expected an error but got output: \(output)", file: file, line: line)
            return nil
        } catch {
            return error
        }
    }

    /// Encodes a CBOR map of short text strings to text strings.
    private func cborMap(_ entries: [(String, String)]) -> Data {
        var bytes: [UInt8] = [0xA0 | UInt8(entries.count)]
        for (key, value) in entries {
            bytes += cborText(key) + cborText(value)
        }
        return Data(bytes)
    }

    /// Encodes a CBOR text string of fewer than 256 bytes.
    private func cborText(_ string: String) -> [UInt8] {
        let utf8 = Array(string.utf8)
        let header: [UInt8] = utf8.count < 24 ? [0x60 | UInt8(utf8.count)] : [0x78, UInt8(utf8.count)]
        return header + utf8
    }
}
