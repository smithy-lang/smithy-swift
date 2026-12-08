//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

@testable import SmithyHTTPAPI
import XCTest

/// `Headers` searches linearly while it is small and builds a name index once it grows.
/// These tests run each behavior at sizes on both sides of that switch.
class HeadersIndexTests: XCTestCase {

    /// Sizes below, at, and well above the index threshold.
    let sizes = [0, 1, 5, 15, 16, 17, 40, 200]

    private func makeHeaders(count: Int) -> Headers {
        var headers = Headers()
        for i in 0..<count {
            headers.add(name: "X-Header-\(i)", value: "value-\(i)")
        }
        return headers
    }

    func test_add_mergesCaseInsensitivelyIntoExistingHeader() {
        for size in sizes {
            var headers = makeHeaders(count: size)
            headers.add(name: "X-Extra", value: "a")
            headers.add(name: "x-extra", value: "b")
            XCTAssertEqual(headers.values(for: "X-EXTRA"), ["a", "b"], "size \(size)")
            XCTAssertEqual(headers.headers.count, size + 1, "size \(size)")
        }
    }

    func test_valuesAndExists_findEveryHeaderCaseInsensitively() {
        for size in sizes {
            let headers = makeHeaders(count: size)
            for i in 0..<size {
                XCTAssertEqual(headers.values(for: "x-header-\(i)"), ["value-\(i)"], "size \(size)")
                XCTAssertTrue(headers.exists(name: "X-HEADER-\(i)"), "size \(size)")
            }
            XCTAssertNil(headers.values(for: "x-missing"), "size \(size)")
            XCTAssertFalse(headers.exists(name: "x-missing"), "size \(size)")
            // A name that differs only in length from a stored one must not match.
            XCTAssertFalse(headers.exists(name: "X-Header-"), "size \(size)")
        }
    }

    func test_update_replacesValuesInPlace() {
        for size in sizes where size > 0 {
            var headers = makeHeaders(count: size)
            let last = size - 1
            headers.update(name: "x-header-\(last)", value: "replaced")
            XCTAssertEqual(headers.values(for: "X-Header-\(last)"), ["replaced"], "size \(size)")
            XCTAssertEqual(headers.headers.count, size, "size \(size)")
            XCTAssertEqual(headers.headers.last?.name, "x-header-\(last)", "size \(size)")
        }
    }

    func test_remove_keepsLaterHeadersFindable() {
        for size in sizes where size > 0 {
            var headers = makeHeaders(count: size)
            headers.remove(name: "x-header-0")
            XCTAssertFalse(headers.exists(name: "X-Header-0"), "size \(size)")
            for i in 1..<size {
                XCTAssertEqual(headers.values(for: "X-Header-\(i)"), ["value-\(i)"], "size \(size)")
            }
            // Adding after a removal merges into the right header.
            if size > 1 {
                headers.add(name: "x-header-\(size - 1)", value: "more")
                XCTAssertEqual(headers.values(for: "X-Header-\(size - 1)"), ["value-\(size - 1)", "more"])
            }
        }
    }

    func test_addAll_keepsRepeatedNamesAndReturnsAllTheirValuesInOrder() {
        for size in sizes {
            var headers = makeHeaders(count: size)
            var other = Headers()
            other.add(name: "x-repeated", value: "first")
            headers.addAll(headers: other)
            var another = Headers()
            another.add(name: "X-REPEATED", value: "second")
            headers.addAll(headers: another)
            XCTAssertEqual(headers.headers.count, size + 2, "size \(size)")
            XCTAssertEqual(headers.values(for: "x-Repeated"), ["first", "second"], "size \(size)")
            XCTAssertEqual(headers.value(for: "x-repeated"), "first,second", "size \(size)")
            // add() merges into the first header of a repeated name.
            headers.add(name: "x-repeated", value: "third")
            XCTAssertEqual(headers.values(for: "x-repeated"), ["first", "third", "second"], "size \(size)")
        }
    }

    func test_assigningHeadersArray_reindexes() {
        for size in sizes {
            var headers = makeHeaders(count: size)
            var array = headers.headers
            array.append(Header(name: "x-direct", value: "1"))
            array.append(Header(name: "X-Direct", value: "2"))
            headers.headers = array
            XCTAssertEqual(headers.values(for: "X-DIRECT"), ["1", "2"], "size \(size)")

            headers.headers.append(Header(name: "x-mutated", value: "m"))
            XCTAssertEqual(headers.values(for: "x-mutated"), ["m"], "size \(size)")

            headers.headers = []
            XCTAssertTrue(headers.isEmpty, "size \(size)")
            XCTAssertNil(headers.values(for: "x-direct"), "size \(size)")
        }
    }

    func test_initFromHTTPLikeList_withRepeatedNamesMergesThem() {
        for size in sizes {
            var headers = makeHeaders(count: size)
            for i in 0..<size {
                headers.add(name: "x-header-\(i)", value: "again")
            }
            XCTAssertEqual(headers.headers.count, size, "size \(size)")
            for i in 0..<size {
                XCTAssertEqual(headers.values(for: "X-Header-\(i)"), ["value-\(i)", "again"], "size \(size)")
            }
        }
    }

    func test_equality_ignoresOrderAtAllSizes() {
        for size in sizes {
            var forward = Headers()
            var backward = Headers()
            for i in 0..<size { forward.add(name: "h\(i)", value: "v\(i)") }
            for i in (0..<size).reversed() { backward.add(name: "h\(i)", value: "v\(i)") }
            XCTAssertEqual(forward, backward, "size \(size)")
            XCTAssertEqual(forward.hashValue, backward.hashValue, "size \(size)")
        }
    }
}

/// `append(_:)` adds headers without indexing them; lookups must still find them, and the next
/// name-based mutation must index them.
class HeadersUnindexedAppendTests: XCTestCase {

    func test_append_headersAreFoundBeforeAndAfterTheyAreIndexed() {
        for size in [0, 1, 15, 16, 40] {
            var headers = Headers()
            for i in 0..<size { headers.add(name: "X-Header-\(i)", value: "value-\(i)") }
            for i in 0..<30 { headers.append(Header(name: "X-Appended-\(i)", value: "a\(i)")) }
            if size > 0 { headers.append(Header(name: "x-header-0", value: "repeat")) }

            func check(_ context: String) {
                for i in 0..<30 {
                    XCTAssertEqual(headers.values(for: "x-appended-\(i)"), ["a\(i)"], "size \(size) \(context)")
                }
                if size > 0 {
                    XCTAssertEqual(headers.values(for: "X-HEADER-0"), ["value-0", "repeat"], "size \(size) \(context)")
                }
                for i in 1..<max(size, 1) {
                    XCTAssertEqual(headers.values(for: "x-header-\(i)"), ["value-\(i)"], "size \(size) \(context)")
                }
                XCTAssertFalse(headers.exists(name: "x-missing"), "size \(size) \(context)")
            }
            check("before indexing")

            // A name-based mutation indexes the appended headers.
            headers.add(name: "x-appended-5", value: "more")
            XCTAssertEqual(headers.values(for: "X-Appended-5"), ["a5", "more"], "size \(size)")
            headers.update(name: "x-appended-5", value: "a5")
            check("after indexing")
        }
    }
}
