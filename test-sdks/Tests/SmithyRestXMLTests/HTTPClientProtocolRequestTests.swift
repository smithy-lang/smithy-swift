//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
import struct Foundation.Data
import struct Smithy.Attributes
import class Smithy.Context
@_spi(SchemaBasedSerde)
import HTTPPayloadTestSDK
import class SmithyHTTPAPI.HTTPRequestBuilder
import class SmithyHTTPAPI.HTTPRequest
@_spi(SchemaBasedSerde)
import struct SmithyRestXML.HTTPClientProtocol
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.DeserializableStruct
@_spi(SchemaBasedSerde)
import struct SmithySerialization.Operation
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.SerializableStruct

// The HTTPPayload test SDK's operations are modeled for restJson1, but the restXml client protocol serializes
// their HTTP bindings the same way.
final class HTTPClientProtocolRequestTests: XCTestCase {

    func test_streamingBlobPayload_itUsesTheContentTypeHeaderWhenSet() async throws {
        let input = StreamingBlobHTTPPayloadInput(contentType: "text/plain", payload: .data(Data("abc".utf8)))
        let request = try serialize(HTTPPayloadClient.streamingBlobHTTPPayloadOperation, input)

        let body = try await request.body.readData()
        XCTAssertEqual(request.headers.values(for: "Content-Type"), ["text/plain"])
        XCTAssertEqual(body, Data("abc".utf8))
    }

    func test_streamingBlobPayload_itUsesOctetStreamWhenContentTypeIsNotSet() async throws {
        let input = StreamingBlobHTTPPayloadInput(payload: .data(Data("abc".utf8)))
        let request = try serialize(HTTPPayloadClient.streamingBlobHTTPPayloadOperation, input)

        XCTAssertEqual(request.headers.values(for: "Content-Type"), ["application/octet-stream"])
    }

    private func serialize<Input: SerializableStruct, Output: DeserializableStruct>(
        _ operation: Operation<Input, Output>,
        _ input: Input
    ) throws -> HTTPRequest {
        let builder = HTTPRequestBuilder()
        try SmithyRestXML.HTTPClientProtocol().serializeRequest(
            operation: operation,
            input: input,
            requestBuilder: builder,
            context: Context(attributes: Attributes())
        )
        return builder.build()
    }
}
