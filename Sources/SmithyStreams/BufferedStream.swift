//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import struct Foundation.Data
import class Foundation.NSLock
import protocol Smithy.Stream
import enum Smithy.StreamError

/// A `Stream` implementation that buffers data in memory.
/// The buffer size depends on the amount of data written and read.
/// Note: This class is thread-safe and async-safe.
/// Note: if data is not read from the stream, the buffer will grow indefinitely until the stream is closed.
///       or reach the maximum size of a `Data` object.
public class BufferedStream: Stream, @unchecked Sendable {

    /// Returns the cumulative length of all data so far written to the stream, if known.
    /// For a buffered stream, the length will only be known if the stream has closed.
    public var length: Int? {
        lock.withLockingClosure {
            _isClosed ? _position + _bufferCount : nil
        }
    }

    /// Returns the current position in the stream
    public var position: Data.Index {
        lock.withLockingClosure {
            _position
        }
    }

    /// The number of bytes that have been read from the stream.
    ///
    /// Access this value only while `lock` is locked, to prevent simultaneous access.
    private var _position: Data.Index = 0

    /// Returns true if the in-memory buffer is empty, false otherwise
    public var isEmpty: Bool {
        lock.withLockingClosure {
            _bufferCount == 0
        }
    }

    /// Returns false, buffered streams are not seekable.
    public var isSeekable: Bool { false }

    /// Returns whether the stream has been closed.  Defaults to `false` on stream creation.
    public var isClosed: Bool {
        lock.withLockingClosure {
            return _isClosed
        }
    }

    /// Access this value only while `lock` is locked, to prevent simultaneous access.
    private var _isClosed: Bool

    /// Contains the chunks of data that have been written to this stream, but not yet fully read.
    ///
    /// Written data is stored as-is, without being copied into a contiguous buffer.
    /// Chunks before `_head` have been fully read and have been replaced with empty `Data`.
    /// No chunk at or after `_head` is empty.
    ///
    /// Access this value only while `lock` is locked, to prevent simultaneous access.
    private var _chunks: [Data] = []

    /// The index in `_chunks` of the chunk containing the next unread byte.
    ///
    /// Access this value only while `lock` is locked, to prevent simultaneous access.
    private var _head = 0

    /// The index, within the chunk at `_head`, of the next unread byte.
    ///
    /// Access this value only while `lock` is locked, to prevent simultaneous access.
    private var _headOffset: Data.Index = 0

    /// The number of bytes currently in the buffer, awaiting read.
    public var bufferCount: Int {
        lock.withLockingClosure {
            _bufferCount
        }
    }

    /// The number of bytes currently in the buffer, awaiting read.
    ///
    /// Access this value only while `lock` is locked, to prevent simultaneous access.
    private var _bufferCount = 0

    private var _error: Error?

    /// When locked, this `NSLock` grants safe, exclusive access to the properties on this type.
    /// Note: `NSLock` is `@Sendable` so it is safe to use with Swift concurrency.
    ///
    /// The lock is not recursive; do not access public properties or methods of this type while holding it.
    private let lock = NSLock()

    /// Holds a continuation and the requested byte count for a stream reader.
    /// Readers are stored in the `readers` queue until data is available to return.
    private struct SuspendedReader {
        /// The continuation for this reader.
        let continuation: CheckedContinuation<Data?, Error>
        /// The maximum number of bytes to be returned to this reader.
        ///
        /// This is just the `count` parameter to `read(upToCount:)` for the suspended read.
        /// This is set to `Int.max` when reading to end-of-stream.
        let byteCount: Int
        /// `true` if this reader should read to the end, `false` otherwise.
        let readsToEnd: Bool
    }

    /// Contains suspended readers that are awaiting data from the stream, if any.
    /// This array is maintained as a first-in, first-out queue,
    /// where the newest reader is at the end of the array,
    /// and the oldest / next reader is at the beginning.
    ///
    /// Access this value only while `lock` is locked, to prevent simultaneous access.
    private var _readers: [SuspendedReader] = []

    /// Initializes a new `BufferedStream` instance.
    /// - Parameters:
    ///   - data: The initial data to buffer.
    ///   - isClosed: Whether the stream is closed.
    public init(data: Data? = nil, isClosed: Bool = false) {
        self._isClosed = isClosed
        if let data { _append(data) }
    }

    /// If this task is released while it still has suspended readers, continue all readers with nil data
    /// so no continuations are left un-continued and readers are informed that the stream is closed.
    deinit {
        _readers.forEach { $0.continuation.resume(returning: nil) }
    }

    /// Reads up to `count` bytes from the stream.
    /// - Parameter count: The maximum number of bytes to read.
    /// - Returns: Data read from the stream, or nil if the stream is closed and no data is available.
    public func read(upToCount count: Int) throws -> Data? {
        try lock.withLockingClosure {
            try _read(upToCount: count)
        }
    }

    /// Call this function only while `lock` is locked, to prevent simultaneous access.
    private func _read(upToCount count: Int) throws -> Data? {

        // throw any previously stored error, if there was one
        // dispose of the error when throwing so it is only thrown once
        if let error = _error {
            _error = nil
            throw error
        }

        let toRead = min(max(count, 0), _bufferCount)

        // if we're closed and there's no data left, return nil
        // this will signal the end of the stream
        guard toRead > 0 else { return _isClosed ? nil : Data() }

        let chunk: Data
        let head = _chunks[_head]
        let headRemaining = head.endIndex - _headOffset
        if toRead <= headRemaining {
            // Fast path: the read is satisfied by the first chunk.
            // Return the whole chunk or a slice of it, without copying.
            chunk = toRead == head.count ? head : head[_headOffset..<(_headOffset + toRead)]
            _consume(toRead, headRemaining: headRemaining)
        } else {
            // The read spans multiple chunks.  Copy them into a single contiguous buffer.
            var buffer = Data(capacity: toRead)
            var remaining = toRead
            while remaining > 0 {
                let head = _chunks[_head]
                let headRemaining = head.endIndex - _headOffset
                let n = min(remaining, headRemaining)
                buffer.append(head[_headOffset..<(_headOffset + n)])
                _consume(n, headRemaining: headRemaining)
                remaining -= n
            }
            chunk = buffer
        }

        _bufferCount -= toRead
        _position += toRead
        return chunk
    }

    /// Advances the read position within the first chunk by `n` bytes,
    /// releasing the chunk if it has been fully read.
    ///
    /// Call this function only while `lock` is locked, to prevent simultaneous access.
    private func _consume(_ n: Int, headRemaining: Int) {
        guard n == headRemaining else {
            _headOffset += n
            return
        }
        // The head chunk is fully read.  Release it and advance to the next chunk.
        _chunks[_head] = Data()
        _head += 1
        if _head == _chunks.count {
            // All chunks are read.  Reset the queue, but keep its storage for reuse.
            _chunks.removeAll(keepingCapacity: true)
            _head = 0
        } else if _head >= 32 && _head * 2 >= _chunks.count {
            // Fully-read chunks make up at least half the queue.  Discard them.
            // This keeps the cost of discarding read chunks amortized O(1).
            _chunks.removeFirst(_head)
            _head = 0
        }
        _headOffset = _chunks.isEmpty ? 0 : _chunks[_head].startIndex
    }

    /// Appends data to the end of the buffer.
    ///
    /// Call this function only while `lock` is locked, or from `init`, to prevent simultaneous access.
    private func _append(_ data: Data) {
        guard !data.isEmpty else { return }
        if _chunks.isEmpty { _headOffset = data.startIndex }
        _chunks.append(data)
        _bufferCount += data.count
    }

    /// Reads from the stream asynchronously.  Readers will suspend if no data is currently available.
    /// - Parameter count: The maximum number of bytes to be returned to the caller.
    /// - Returns: A chunk of data from the stream.
    public func readAsync(upToCount count: Int) async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            lock.withLockingClosure {
                // Add a new reader to the queue, then service the readers if any data is waiting.
                let reader = SuspendedReader(continuation: continuation, byteCount: count, readsToEnd: false)
                _readers.append(reader)
                _serviceReadersIfPossible()
            }
        }
    }

    /// Reads all data from the stream.
    /// It uses `read(upToCount:)` to read data in chunks.
    /// This function will block and wait until the stream is closed before returning the data read from the stream.
    /// - Returns: Data read from the stream, or nil if the stream is closed and no data is available.
    public func readToEnd() throws -> Data? {
        var data = Data()

        while let next = try read(upToCount: Int.max) {
            if data.isEmpty {
                data = next
            } else {
                data.append(next)
            }
        }

        return lock.withLockingClosure {
            // if we're closed and there's no data left, return nil
            // this will signal the end of the stream
            if _isClosed && data.isEmpty {
                return nil
            }

            return data
        }
    }

    public func readToEndAsync() async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            lock.withLockingClosure {
                // Add a new reader to the queue, then service the readers if any data is waiting.
                let reader = SuspendedReader(continuation: continuation, byteCount: Int.max, readsToEnd: true)
                _readers.append(reader)
                _serviceReadersIfPossible()
            }
        }
    }

    /// Writes the specified data to the stream.
    /// Then, continues a suspended reader (if any) to read the data.
    /// - Parameter data: The data to write.
    /// - Throws: `StreamError.writeToClosedStream` if a write is attempted after the stream is closed.
    public func write(contentsOf data: Data) throws {
        try lock.withLockingClosure {
            // Do not allow writing to stream once it closes.
            // This ensures length of stream does not change once it reports a length.
            // Throw `StreamError.writeToClosedStream` to alert the caller.
            guard !_isClosed else {
                throw StreamError.writeToClosedStream("Attempt to write to closed stream")
            }
            // append the data to the buffer
            // this will increase the in-memory size of the buffer
            _append(data)
            // If any clients are waiting to read data, service them.
            _serviceReadersIfPossible()
        }
    }

    /// Closes the stream.
    public func close() {
        close(error: nil)
    }

    /// Closes the stream.
    public func closeWithError(_ error: Error) {
        close(error: error)
    }

    private func close(error: Error?) {
        lock.withLockingClosure {
            guard !_isClosed else { return }
            _isClosed = true
            if let error { _error = error }
            _serviceReadersIfPossible()
        }
    }

    /// If there is a client waiting to read data, and there is unread data remaining in the buffer,
    /// read the data and pass it to the reader via the continuation.
    /// Continue until there are no clients or no data.
    ///
    /// Call this function only while `lock` is locked, to prevent simultaneous access.
    private func _serviceReadersIfPossible() {
        while !_readers.isEmpty {
            let suspendedReader = _readers[0]  // Don't remove the client from the array yet
            do {
                let data: Data?
                if suspendedReader.readsToEnd {
                    guard _isClosed else { return }  // Don't read until the stream closes when reading to end
                    data = try _read(upToCount: suspendedReader.byteCount)
                    _ = _readers.removeFirst()
                } else {
                    data = try _read(upToCount: suspendedReader.byteCount)
                    if let data, data.isEmpty { return }  // this means stream is still open but has no data
                    _ = _readers.removeFirst()
                }
                suspendedReader.continuation.resume(returning: data)
            } catch {
                _ = _readers.removeFirst()
                suspendedReader.continuation.resume(throwing: error)
            }
        }
    }
}
