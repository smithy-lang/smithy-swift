//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Smithy
import SmithyChecksums
import SmithyStreams
import XCTest
@testable import ClientRuntime
import AwsCommonRuntimeKit

class ValidatingBufferedStreamTests: XCTestCase {
    private let data = Data("Hello world".utf8)

    override func setUp() {
        CommonRuntimeKit.initialize()
    }

    func testPartialReadThenReadDataValidates() async throws {
        let body = validatingBody(expectedChecksum: "i9aeUg==")
        guard case .stream(let stream) = body else { return XCTFail("Expected a stream body") }

        let head = try XCTUnwrap(try stream.read(upToCount: 5))
        let rest = try await body.readData()
        XCTAssertEqual(head + (rest ?? Data()), data)
    }

    func testChunkedReadsDetectMismatch() throws {
        let body = validatingBody(expectedChecksum: "AAAAAA==")
        guard case .stream(let stream) = body else { return XCTFail("Expected a stream body") }

        XCTAssertThrowsError(try { while try stream.read(upToCount: 5) != nil {} }()) {
            XCTAssert($0 is ChecksumMismatchException)
        }
    }

    func testAsyncChunkedReadsValidateWhenStreamClosesAfterLastChunk() async throws {
        let bufferedStream = BufferedStream()
        let body = ByteStream.getChecksumValidatingBody(
            stream: bufferedStream,
            expectedChecksum: "AAAAAA==",
            checksumAlgorithm: .crc32
        )
        guard case .stream(let stream) = body else { return XCTFail("Expected a stream body") }

        try bufferedStream.write(contentsOf: data)
        let lastChunk = try await stream.readAsync(upToCount: data.count)
        XCTAssertEqual(lastChunk, data)
        bufferedStream.close()

        do {
            _ = try await stream.readAsync(upToCount: data.count)
            XCTFail("Expected ChecksumMismatchException on the read after the stream closed")
        } catch is ChecksumMismatchException {}
    }

    func testEmptyBodyIsNotValidated() async throws {
        let body = validatingBody(Data(), expectedChecksum: "i9aeUg==")
        let emptyData = try await body.readData()
        XCTAssertTrue(emptyData?.isEmpty ?? true)
    }

    private func validatingBody(_ bodyData: Data? = nil, expectedChecksum: String) -> ByteStream {
        ByteStream.getChecksumValidatingBody(
            stream: BufferedStream(data: bodyData ?? data, isClosed: true),
            expectedChecksum: expectedChecksum,
            checksumAlgorithm: .crc32
        )
    }
}
