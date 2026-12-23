//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

public struct Headers: Sendable {

    /// The headers, in the order they were added.
    ///
    /// Assigning to this property, or mutating it in place, discards the name index; the next
    /// name-based mutation rebuilds it in O(n) time.  Prefer the methods on `Headers`.
    public var headers: [Header] {
        get { storage }
        set {
            storage = newValue
            discardIndex()
        }
    }

    /// The stored headers.  Names may repeat, since `addAll(headers:)` and `append(_:)` do not merge.
    private var storage: [Header] = []

    /// Maps each case-insensitive header name to the index of the first header in `storage` with that name,
    /// for the headers in `storage[..<indexedCount]`.
    ///
    /// The index is built only once `storage` holds `indexThreshold` headers; a linear search of a short
    /// array is faster than hashing, and an empty dictionary allocates nothing.  It is also brought up to
    /// date by mutations that look headers up by name.  `append(_:)` and `addAll(headers:)` leave the
    /// headers they add unindexed; the request serializer appends every header it writes, so serializing
    /// a request never hashes a header name.
    private var index: [HeaderName: Int] = [:]

    /// The number of leading headers in `storage` that `index` covers.  Zero when there is no index.
    private var indexedCount = 0

    /// Whether some name appears on more than one of the indexed headers.  When `false`, the header found
    /// through `index` is the only indexed header with its name.
    private var hasRepeatedNames = false

    /// The header count at which the name index is built.
    static let indexThreshold = 16

    /// Creates an empty instance.
    public init() {}

    /// Creates an instance from a `[String: String]`. Duplicate case-insensitive names are collapsed into the last name
    /// and value encountered.
    public init(_ dictionary: [String: String]) {
        self.init()

        dictionary.forEach { add(name: $0.key, value: $0.value)}
    }

    /// Creates an instance from a `[String: [String]]`.
    public init(_ dictionary: [String: [String]]) {
        self.init()

        dictionary.forEach { key, values in add(name: key, values: values) }
    }

    /// Case-insensitively updates or appends a `Header` into the instance using the provided `name` and `value`.
    ///
    /// - Parameters:
    ///   - name:  The `String` name.
    ///   - value: The `String` value.
    public mutating func add(name: String, value: String) {
        let header = Header(name: name, value: value)
        add(header)
    }

    /// Case-insensitively updates the value of a `Header` by appending the new values to it or appends a `Header`
    /// into the instance using the provided `name` and `values`.
    ///
    /// - Parameters:
    ///   - name:  The `String` name.
    ///   - values: The `[String]` values.
    public mutating func add(name: String, values: [String]) {
        let header = Header(name: name, values: values)
        add(header)
    }

    /// Case-insensitively updates the value of a `Header` by appending the new values to it or appends a `Header`
    /// into the instance using the provided `Header`.
    ///
    /// - Parameters:
    ///   - header:  The `Header` to be added or updated.
    public mutating func add(_ header: Header) {
        updateIndex()
        guard let index = firstIndex(of: header.name) else {
            storage.append(header)
            updateIndex()
            return
        }
        storage[index].value.append(contentsOf: header.value)
    }

    /// Case-insensitively updates the value of a `Header` by replacing the values of it or appends a `Header`
    /// into the instance if it does not exist using the provided `Header`.
    ///
    /// - Parameters:
    ///   - header:  The `Header` to be added or updated.
    public mutating func update(_ header: Header) {
        updateIndex()
        guard let index = firstIndex(of: header.name) else {
            storage.append(header)
            updateIndex()
            return
        }
        // The replacement's name matches the old one case-insensitively, so the index stays valid.
        storage[index] = header
    }

    /// Case-insensitively updates the value of a `Header` by replacing the values of it or appends a `Header`
    /// into the instance if it does not exist using the provided `Header`.
    ///
    /// - Parameters:
    ///   - header:  The `Header` to be added or updated.
    public mutating func update(name: String, value: [String]) {
        let header = Header(name: name, values: value)
        update(header)
    }

    /// Case-insensitively updates the value of a `Header` by replacing the values of it or appends a `Header`
    /// into the instance if it does not exist using the provided `Header`.
    ///
    /// - Parameters:
    ///   - header:  The `Header` to be added or updated.
    public mutating func update(name: String, value: String) {
        let header = Header(name: name, value: value)
        update(header)
    }

    /// Case-insensitively adds all `Headers` into the instance using the provided `[Headers]` array.
    ///
    /// - Parameters:
    ///   - headers:  The `Headers` object.
    public mutating func addAll(headers otherHeaders: Headers) {
        guard !storage.isEmpty else {
            // Nothing to append to, so take the other instance's headers and index as they are.
            self = otherHeaders
            return
        }
        // The appended headers are indexed by the next name-based mutation.
        storage.append(contentsOf: otherHeaders.storage)
    }

    /// Case-insensitively removes a `Header`, if it exists, from the instance.
    ///
    /// - Parameter name: The name of the `HTTPHeader` to remove.
    public mutating func remove(name: String) {
        updateIndex()
        guard let index = firstIndex(of: name) else { return }
        storage.remove(at: index)
        // Every header after the removed one has moved, so the index must be rebuilt.
        discardIndex()
        updateIndex()
    }

    /// Case-insensitively find a header's values by name.
    ///
    /// - Parameter name: The name of the header to search for, case-insensitively.
    ///
    /// - Returns: The values of the header, if they exist.
    public func values(for name: String) -> [String]? {
        guard let first = firstIndex(of: name) else { return nil }
        // A name almost always matches a single header, whose values are then returned
        // as-is rather than copied into a fresh array.
        var values = storage[first].value
        // No header before the first match can match.  When no indexed name repeats, no other
        // indexed header can match either, so only the unindexed headers need searching.
        let searchStart = indexedCount > 0 && !hasRepeatedNames ? max(first + 1, indexedCount) : first + 1
        for header in storage[searchStart...] where header.name.isCaseInsensitivelyEqual(to: name) {
            values.append(contentsOf: header.value)
        }
        return values
    }

    /// Case-insensitively find a header's value by name.
    ///
    /// - Parameter name: The name of the header to search for, case-insensitively.
    ///
    /// - Returns: The value of header as a comma delimited string, if it exists.
    public func value(for name: String) -> String? {
        guard let values = values(for: name) else { return nil }
        return values.joined(separator: ",")
    }

    public func exists(name: String) -> Bool {
        firstIndex(of: name) != nil
    }

    /// The dictionary representation of all headers.
    ///
    /// This representation does not preserve the current order of the instance.
    public var dictionary: [String: [String]] {
        let namesAndValues = storage.map { ($0.name, $0.value) }
        return Dictionary(namesAndValues) { (first, last) -> [String] in
            first + last
        }
    }

    public var isEmpty: Bool {
        storage.isEmpty
    }

    // MARK: - Unmerged appends

    /// The number of headers stored, counting repeated names separately.
    var count: Int { storage.count }

    /// Appends `header` without merging it into an existing header of the same name.
    ///
    /// The header is not indexed until a name-based mutation brings the index up to date.
    mutating func append(_ header: Header) {
        storage.append(header)
    }

    /// Appends `value` to the values of the header at `position`.
    mutating func appendValue(_ value: String, toHeaderAt position: Int) {
        storage[position].value.append(value)
    }

    // MARK: - Index maintenance

    /// The index of the first header named `name`, case-insensitively.
    ///
    /// Uses the index for the indexed headers, then searches the rest linearly.
    private func firstIndex(of name: String) -> Int? {
        var searchStart = 0
        if indexedCount > 0 {
            if let position = index[HeaderName(name)] { return position }
            searchStart = indexedCount
        }
        return storage[searchStart...].firstIndex { $0.name.isCaseInsensitivelyEqual(to: name) }
    }

    /// Indexes any headers not yet indexed, if there are enough headers to index.
    private mutating func updateIndex() {
        guard indexedCount < storage.count, storage.count >= Self.indexThreshold else { return }
        if indexedCount == 0 {
            index.reserveCapacity(storage.count * 2)
        }
        for position in indexedCount..<storage.count {
            let key = HeaderName(storage[position].name)
            if index[key] == nil {
                index[key] = position
            } else {
                hasRepeatedNames = true
            }
        }
        indexedCount = storage.count
    }

    private mutating func discardIndex() {
        index = [:]
        indexedCount = 0
        hasRepeatedNames = false
    }
}

/// A header name that hashes and compares equal ignoring ASCII case, for use as a dictionary key.
private struct HeaderName: Hashable {
    let name: String

    init(_ name: String) {
        self.name = name
    }

    static func == (lhs: HeaderName, rhs: HeaderName) -> Bool {
        lhs.name.isCaseInsensitivelyEqual(to: rhs.name)
    }

    func hash(into hasher: inout Hasher) {
        // Pack the case-folded bytes eight at a time so the hasher is fed words, not single bytes.
        var word: UInt64 = 0
        var shift: UInt64 = 0
        for byte in name.utf8 {
            word |= UInt64(byte.asciiLowercased) << shift
            shift += 8
            if shift == 64 {
                hasher.combine(word)
                word = 0
                shift = 0
            }
        }
        hasher.combine(word)
        hasher.combine(name.utf8.count)
    }
}

extension Headers: Equatable {
    /// Returns a boolean value indicating whether two values are equal irrespective of order.
    /// - Parameters:
    ///   - lhs: The first `Headers` to compare.
    ///   - rhs: The second `Headers` to compare.
    /// - Returns: `true` if the two values are equal irrespective of order, otherwise `false`.
    public static func == (lhs: Headers, rhs: Headers) -> Bool {
        let lhsHeaders = lhs.storage.sorted()
        let rhsHeaders = rhs.storage.sorted()
        return lhsHeaders == rhsHeaders
    }
}

extension Headers: Hashable {

    public func hash(into hasher: inout Hasher) {
        hasher.combine(storage.sorted())
    }
}

extension String {

    /// Whether this string and `other` are equal, ignoring case.
    ///
    /// An HTTP field name is a token, and so is ASCII, by specification:
    /// https://www.rfc-editor.org/rfc/rfc9110#section-5.1
    /// Equality is therefore decided by comparing UTF-8 bytes with ASCII case folding, which unlike
    /// `lowercased()` allocates nothing.  ASCII case folding also preserves length, so names of
    /// different lengths are rejected without comparing them at all.
    ///
    /// Header names are compared once per stored header on every lookup, so this is on the hot path
    /// for both request serialization and response deserialization.
    func isCaseInsensitivelyEqual(to other: String) -> Bool {
        let lhs = self.utf8
        let rhs = other.utf8
        guard lhs.count == rhs.count else { return false }
        var lhsIterator = lhs.makeIterator()
        var rhsIterator = rhs.makeIterator()
        while let lhsByte = lhsIterator.next(), let rhsByte = rhsIterator.next() {
            guard lhsByte.asciiLowercased == rhsByte.asciiLowercased else { return false }
        }
        return true
    }

    /// Whether this string begins with `prefix`, ignoring case.
    ///
    /// Folds ASCII case over UTF-8 bytes for the same reasons as ``isCaseInsensitivelyEqual(to:)``.
    func hasCaseInsensitivePrefix(_ prefix: String) -> Bool {
        var iterator = self.utf8.makeIterator()
        for prefixByte in prefix.utf8 {
            guard let byte = iterator.next() else { return false } // This string is the shorter one.
            guard byte.asciiLowercased == prefixByte.asciiLowercased else { return false }
        }
        return true
    }
}

extension UInt8 {

    /// This byte, lowercased if it is an uppercase ASCII letter and unchanged otherwise.
    @inline(__always)
    var asciiLowercased: UInt8 {
        (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(self) ? self | 0x20 : self
    }
}

public struct Header: Sendable {
    public var name: String
    public var value: [String]

    public init(name: String, values: [String]) {
        self.name = name
        self.value = values
    }

    public init(name: String, value: String) {
        self.name = name
        self.value = [value]
    }
}

extension Header: Equatable {
    public static func == (lhs: Header, rhs: Header) -> Bool {
        return lhs.name == rhs.name && lhs.value.sorted() == rhs.value.sorted()
    }
}

extension Header: Hashable {

    public func hash(into hasher: inout Hasher) {
        hasher.combine(name)
        hasher.combine(value.sorted())
    }
}

extension Header: Comparable {
    /// Compares two `Header` instances by name.
    /// - Parameters:
    ///  - lhs: The first `Header` to compare.
    /// - rhs: The second `Header` to compare.
    /// - Returns: `true` if the first `Header`'s name is less than the second `Header`'s name, otherwise `false`.
    public static func < (lhs: Header, rhs: Header) -> Bool {
        return lhs.name < rhs.name
    }
}

extension Headers: CustomDebugStringConvertible {
    public var debugDescription: String {
        return dictionary.map {"\($0.key): \($0.value.joined(separator: ", "))"}.joined(separator: ", \n")
    }
}
