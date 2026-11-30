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
import struct SmithyRestJSON1.HTTPClientProtocol
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.DeserializableStruct
@_spi(SchemaBasedSerde)
import struct SmithySerialization.Operation
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.SerializableStruct

final class HTTPClientProtocolRequestTests: XCTestCase {

    // MARK: - Payloads that are not set

    func test_structurePayload_itSendsAnEmptyJSONObjectWhenNotSet() async throws {
        let request = try serialize(HTTPPayloadClient.structureHTTPPayloadOperation, StructureHTTPPayloadInput())

        let body = try await request.body.readData()
        XCTAssertEqual(body, Data("{}".utf8))
        XCTAssertEqual(request.headers.value(for: "Content-Type"), "application/json")
    }

    func test_documentPayload_itSendsAnEmptyJSONObjectWhenNotSet() async throws {
        let request = try serialize(HTTPPayloadClient.documentHTTPPayloadOperation, DocumentHTTPPayloadInput())

        let body = try await request.body.readData()
        XCTAssertEqual(body, Data("{}".utf8))
        XCTAssertEqual(request.headers.value(for: "Content-Type"), "application/json")
    }

    func test_unionPayload_itSendsNoPayloadWhenNotSet() async throws {
        let request = try serialize(HTTPPayloadClient.unionHTTPPayloadOperation, UnionHTTPPayloadInput())

        let body = try await request.body.readData()
        XCTAssertTrue(body?.isEmpty ?? true)
        XCTAssertNil(request.headers.value(for: "Content-Type"))
    }

    // MARK: - Payloads that are set

    func test_structurePayload_itSendsThePayloadWhenSet() async throws {
        let input = StructureHTTPPayloadInput(payload: .init(a: "xyz", b: 321, c: true))
        let request = try serialize(HTTPPayloadClient.structureHTTPPayloadOperation, input)

        let body = try await request.body.readData()
        XCTAssertEqual(body, Data(#"{"a":"xyz","b":321,"c":true}"#.utf8))
        XCTAssertEqual(request.headers.value(for: "Content-Type"), "application/json")
    }

    func test_unionPayload_itSendsThePayloadWhenSet() async throws {
        let request = try serialize(HTTPPayloadClient.unionHTTPPayloadOperation, UnionHTTPPayloadInput(payload: .b(456)))

        let body = try await request.body.readData()
        XCTAssertEqual(body, Data(#"{"b":456}"#.utf8))
    }

    // MARK: - Streaming payloads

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

    // MARK: - Helpers

    private func serialize<Input: SerializableStruct, Output: DeserializableStruct>(
        _ operation: Operation<Input, Output>,
        _ input: Input
    ) throws -> HTTPRequest {
        let builder = HTTPRequestBuilder()
        try SmithyRestJSON1.HTTPClientProtocol().serializeRequest(
            operation: operation,
            input: input,
            requestBuilder: builder,
            context: Context(attributes: Attributes())
        )
        return builder.build()
    }
}
