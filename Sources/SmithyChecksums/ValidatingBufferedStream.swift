//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import struct Foundation.Data
import class Foundation.NSRecursiveLock
import protocol Smithy.Stream
import protocol SmithyChecksumsAPI.Checksum
import enum SmithyChecksumsAPI.ChecksumAlgorithm
import class SmithyStreams.BufferedStream

@_spi(SmithyChecksums)
public class ValidatingBufferedStream: @unchecked Sendable {
    private var stream: BufferedStream
    private var checksumAlgorithm: ChecksumAlgorithm
    private var checksum: (any Checksum)?
    private var expectedChecksum: String
    private let lock = NSRecursiveLock()

    public init(stream: BufferedStream, expectedChecksum: String, checksumAlgorithm: ChecksumAlgorithm) {
        self.stream = stream
        self.expectedChecksum = expectedChecksum
        self.checksumAlgorithm = checksumAlgorithm
        self.checksum = checksumAlgorithm.createChecksum()
    }
}

extension ValidatingBufferedStream: Stream {

    public var position: Data.Index {
        self.stream.position
    }

    public var length: Int? {
        self.stream.length
    }

    public var isEmpty: Bool {
        self.stream.isEmpty
    }

    public var isSeekable: Bool {
        self.stream.isSeekable
    }

    public func read(upToCount count: Int) throws -> Data? {
        try lock.withLockingClosure { try validate(try self.stream.read(upToCount: count)) }
    }

    public func readAsync(upToCount count: Int) async throws -> Data? {
        let data = try await self.stream.readAsync(upToCount: count)
        return try lock.withLockingClosure { try validate(data) }
    }

    public func readToEnd() throws -> Data? {
        try lock.withLockingClosure { try validate(try self.stream.readToEnd()) }
    }

    public func readToEndAsync() async throws -> Data? {
        let data = try await self.stream.readToEndAsync()
        return try lock.withLockingClosure { try validate(data) }
    }

    /// Feeds data read from the stream into the checksum and, once a non-empty stream has been fully read,
    /// throws `ChecksumMismatchException` if the computed checksum does not match the expected one.
    /// Call only while holding `lock`.
    private func validate(_ data: Data?) throws -> Data? {
        if let data, !data.isEmpty {
            try checksum?.update(chunk: data)
        }
        if let length = self.length, length > 0, self.position == length, let checksum {
            self.checksum = nil
            let actualChecksum = try checksum.digest().toBase64String()
            if expectedChecksum != actualChecksum {
                throw ChecksumMismatchException.message(
                    "Checksum mismatch. Expected \(expectedChecksum) but was \(actualChecksum)"
                )
            }
        }
        return data
    }

    public func write(contentsOf data: Data) throws {
        try self.stream.write(contentsOf: data)
    }

    public func close() {
        self.stream.close()
    }

    public func closeWithError(_ error: Error) {
        self.stream.closeWithError(error)
    }

}
