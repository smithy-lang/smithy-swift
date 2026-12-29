//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
@_spi(SchemaBasedSerde)
import Smithy
@_spi(SchemaBasedSerde)
import SmithyHTTPAPI
import struct SmithySerialization.SerializerError
@_spi(SchemaBasedSerde)
import HTTPBindingsTestSDK

final class HTTPBindingsSerializerTests: XCTestCase {

    func test_allUnboundMembers_allGetSerializedToBody() throws {
        let operation = HTTPBindingsClient.allUnboundMembersOperation
        let input = AllUnboundMembersInput(a: "xyz", b: 321, c: true)

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(try subject.data, Data(#"{"a":"xyz","b":321,"c":true}"#.utf8))
    }

    func test_allBoundMembers_noneGetSerializedToBody() throws {
        let operation = HTTPBindingsClient.allBoundMembersOperation
        let input = AllBoundMembersInput(a: "xyz", b: 321, c: true)

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertNil(try subject.data)
        XCTAssertNil(subject.mediaType)
    }

    // MARK: - Headers

    // Explicit `@httpHeader` bindings and `@httpPrefixHeaders` entries both appear when their names
    // don't collide, and neither is included in the body.
    func test_headerAndPrefixHeaders_noCollision_mergesBoth() throws {
        let operation = HTTPBindingsClient.headerAndPrefixHeadersOperation
        let input = HeaderAndPrefixHeadersInput(
            body: "abc",
            prefixHeaders: ["X-Foo": "Foo"],
            specific: "Specific"
        )

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(
            subject.headers,
            Headers(["X-Specific": "Specific", "X-Foo": "Foo", "Content-Type": "application/json"])
        )
        XCTAssertEqual(try subject.data, Data(#"{"body":"abc"}"#.utf8))
    }

    // When a `@httpPrefixHeaders` entry resolves to the name of an explicit `@httpHeader` binding,
    // the header binding wins and the colliding entry is dropped.  The prefix-bound member is
    // serialized before the header-bound one here, so the merge cannot depend on member order.
    func test_headerAndPrefixHeaders_collision_headerWinsAndPrefixEntryDropped() throws {
        let operation = HTTPBindingsClient.headerAndPrefixHeadersOperation
        let input = HeaderAndPrefixHeadersInput(
            prefixHeaders: ["X-Specific": "dropped", "X-Kept": "yes"],
            specific: "fromHeader"
        )

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(
            subject.headers,
            Headers(["X-Specific": "fromHeader", "X-Kept": "yes", "Content-Type": "application/json"])
        )
    }

    // A colliding name is matched case-insensitively, as HTTP header names are.
    func test_headerAndPrefixHeaders_collisionInDifferentCase_headerStillWins() throws {
        let operation = HTTPBindingsClient.headerAndPrefixHeadersOperation
        let input = HeaderAndPrefixHeadersInput(
            prefixHeaders: ["x-specific": "dropped"],
            specific: "fromHeader"
        )

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(
            subject.headers,
            Headers(["X-Specific": "fromHeader", "Content-Type": "application/json"])
        )
    }

    // `@httpPrefixHeaders` keys that differ only in case name the same header, since header names
    // are case-insensitive.  Every value reaches the request; none is dropped as a collision.
    func test_headerAndPrefixHeaders_prefixKeysDifferingOnlyInCase_keepAllValues() throws {
        let operation = HTTPBindingsClient.headerAndPrefixHeadersOperation
        let input = HeaderAndPrefixHeadersInput(
            prefixHeaders: ["X-Foo": "first", "x-foo": "second"],
            specific: "Specific"
        )

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        let headers = subject.headers
        XCTAssertEqual(headers.headers.count, 3) // X-Specific, X-Foo, and Content-Type
        // A dictionary's iteration order is unspecified, so the order of the values is too.
        XCTAssertEqual(headers.values(for: "X-Foo")?.sorted(), ["first", "second"])
        XCTAssertEqual(headers.values(for: "X-Specific"), ["Specific"])
    }

    // Merging prefix headers into the explicit headers must not accumulate into the header
    // serializer, so the headers are the same no matter how many times they are read.
    func test_headerAndPrefixHeaders_headersAreStableAcrossReads() throws {
        let operation = HTTPBindingsClient.headerAndPrefixHeadersOperation
        let input = HeaderAndPrefixHeadersInput(prefixHeaders: ["X-Foo": "Foo"], specific: "Specific")

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(subject.headers, subject.headers)
        XCTAssertEqual(
            subject.headers,
            Headers(["X-Specific": "Specific", "X-Foo": "Foo", "Content-Type": "application/json"])
        )
    }

    // MARK: - Query items

    // A list-valued `@httpQuery` member must produce one query item per element, in order.
    // (Regression: the query/query-params merge previously collapsed repeated names to one value.)
    func test_queryList_preservesAllRepeatedValues() throws {
        let operation = HTTPBindingsClient.queryAndQueryParamsOperation
        let input = QueryAndQueryParamsInput(words: ["a", "b", "c"])

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(subject.queryItems, [
            URIQueryItem(name: "Word", value: "a"),
            URIQueryItem(name: "Word", value: "b"),
            URIQueryItem(name: "Word", value: "c"),
        ])
    }

    // With no name collision, explicit `@httpQuery` items and `@httpQueryParams` entries both appear,
    // with the explicit query items first.
    func test_queryAndQueryParams_noCollision_mergesBoth() throws {
        let operation = HTTPBindingsClient.queryAndQueryParamsOperation
        let input = QueryAndQueryParamsInput(params: ["Extra": "x"], words: ["a", "b"])

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(subject.queryItems, [
            URIQueryItem(name: "Word", value: "a"),
            URIQueryItem(name: "Word", value: "b"),
            URIQueryItem(name: "Extra", value: "x"),
        ])
    }

    // When a `@httpQueryParams` key collides with an explicit list-valued `@httpQuery` name, the query
    // binding wins: all of its repeated values are kept and the colliding params entry is dropped,
    // while non-colliding params entries are retained.
    func test_queryAndQueryParams_collision_queryWinsAndParamsEntryDropped() throws {
        let operation = HTTPBindingsClient.queryAndQueryParamsOperation
        let input = QueryAndQueryParamsInput(params: ["Word": "dropped", "Kept": "yes"], words: ["a", "b"])

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(subject.queryItems, [
            URIQueryItem(name: "Word", value: "a"),
            URIQueryItem(name: "Word", value: "b"),
            URIQueryItem(name: "Kept", value: "yes"),
        ])
    }

    // A scalar `@httpQuery` binding also takes precedence over a colliding `@httpQueryParams` key.
    func test_scalarQueryAndQueryParams_collision_queryWins() throws {
        let operation = HTTPBindingsClient.scalarQueryAndQueryParamsOperation
        let input = ScalarQueryAndQueryParamsInput(key: "fromQuery", params: ["Key": "dropped", "Kept": "yes"])

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(subject.queryItems, [
            URIQueryItem(name: "Key", value: "fromQuery"),
            URIQueryItem(name: "Kept", value: "yes"),
        ])
    }

    // MARK: - Required query members

    // Only the required members need a value; an optional one may be left out.
    func test_requiredQuery_withAllRequiredValues_serializes() throws {
        let operation = HTTPBindingsClient.requiredQueryOperation
        let input = RequiredQueryInput(key: "k", words: ["a", "b"])

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(subject.queryItems, [
            URIQueryItem(name: "Key", value: "k"),
            URIQueryItem(name: "Word", value: "a"),
            URIQueryItem(name: "Word", value: "b"),
        ])
    }

    // Empty values are still values.  An empty list adds no query items, but it is not missing.
    func test_requiredQuery_withEmptyValues_serializes() throws {
        let operation = HTTPBindingsClient.requiredQueryOperation
        let input = RequiredQueryInput(key: "", words: [])

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(subject.queryItems, [URIQueryItem(name: "Key", value: "")])
    }

    // A required query member that is not set fails the request instead of being left out of it, even
    // when the other members are set.  The error names the member that is missing.
    func test_requiredQuery_withMissingValue_throws() throws {
        let operation = HTTPBindingsClient.requiredQueryOperation
        let cases: [(missing: String, input: RequiredQueryInput)] = [
            ("key", RequiredQueryInput(optional: "o", words: ["a"])),
            ("words", RequiredQueryInput(key: "k", optional: "o")),
        ]

        for (missing, input) in cases {
            let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)

            XCTAssertThrowsError(try input.serialize(subject)) { error in
                XCTAssertTrue(error is SerializerError, "\(error)")
                XCTAssertTrue("\(error)".contains("RequiredQueryInput$\(missing) "), "\(error)")
            }
        }
    }

    // An `@httpQueryParams` entry with the same name does not stand in for a required member.
    func test_requiredQuery_withValueOnlyInQueryParams_throws() throws {
        let operation = HTTPBindingsClient.requiredQueryOperation
        let input = RequiredQueryInput(params: ["Key": "k"], words: ["a"])

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)

        XCTAssertThrowsError(try input.serialize(subject)) { error in
            XCTAssertTrue(error is SerializerError, "\(error)")
        }
    }

    // MARK: - URI

    // An operation with no literal query string in its URI produces no query items of its own.
    func test_uri_withNoLiteralQuery() throws {
        let operation = HTTPBindingsClient.allBoundMembersOperation
        let input = AllBoundMembersInput(a: "a b/c")

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(try subject.uri, "/AllBoundMembers/a%20b%2Fc/")
        XCTAssertEqual(subject.queryItems, [])
    }

    // A label that is never given a value fails the request instead of leaving `{a}` in its path.
    func test_uri_withMissingLabelValue_throws() throws {
        let operation = HTTPBindingsClient.allBoundMembersOperation
        let input = AllBoundMembersInput()

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertThrowsError(try subject.uri) { error in
            XCTAssertTrue(error is SerializerError, "\(error)")
        }
    }

    // An empty label value fails the request instead of leaving an empty segment in its path.
    func test_serialize_withEmptyLabelValue_throws() throws {
        let operation = HTTPBindingsClient.allBoundMembersOperation
        let input = AllBoundMembersInput(a: "")

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)

        XCTAssertThrowsError(try input.serialize(subject)) { error in
            XCTAssertTrue(error is SerializerError, "\(error)")
        }
    }

    // The literal query string is not part of the path, and labels in the path are still substituted.
    func test_uri_withLiteralQuery_splitsPathFromQuery() throws {
        let operation = HTTPBindingsClient.literalQueryOperation
        let input = LiteralQueryInput(name: "a b")

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(try subject.uri, "/LiteralQuery/a%20b")
        XCTAssertEqual(subject.queryItems, [
            URIQueryItem(name: "x-id", value: "Literal"),
            URIQueryItem(name: "uploads", value: nil),
        ])
    }

    // A label whose value contains a `?` must not be mistaken for the start of the query string.
    func test_uri_withLabelValueContainingQuestionMark() throws {
        let operation = HTTPBindingsClient.literalQueryOperation
        let input = LiteralQueryInput(name: "a?b")

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(try subject.uri, "/LiteralQuery/a%3Fb")
        XCTAssertEqual(subject.queryItems, [
            URIQueryItem(name: "x-id", value: "Literal"),
            URIQueryItem(name: "uploads", value: nil),
        ])
    }

    // MARK: - Literal query items

    // Literal names & values are sent exactly as they appear in the model; they are neither
    // percent-decoded nor re-encoded.  A literal with no value gets a `nil` value, which is
    // rendered without a `=`.
    func test_literalQuery_itemsAreSentVerbatim() throws {
        let operation = HTTPBindingsClient.verbatimLiteralQueryOperation
        let input = VerbatimLiteralQueryInput()

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(try subject.uri, "/VerbatimLiteralQuery")
        XCTAssertEqual(subject.queryItems, [
            URIQueryItem(name: "plus", value: "a+b"),
            URIQueryItem(name: "encoded", value: "a%20b"),
            URIQueryItem(name: "flag", value: nil),
        ])
    }

    // Literal query items come first, then explicit `@httpQuery` items, then `@httpQueryParams`.
    func test_literalQuery_mergesWithQueryAndQueryParams() throws {
        let operation = HTTPBindingsClient.literalQueryOperation
        let input = LiteralQueryInput(name: "n", params: ["Extra": "x"], words: ["a", "b"])

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(subject.queryItems, [
            URIQueryItem(name: "x-id", value: "Literal"),
            URIQueryItem(name: "uploads", value: nil),
            URIQueryItem(name: "Word", value: "a"),
            URIQueryItem(name: "Word", value: "b"),
            URIQueryItem(name: "Extra", value: "x"),
        ])
    }

    // A `@httpQueryParams` key that collides with a literal query name is dropped, just as it is
    // when it collides with an explicit `@httpQuery` name.
    func test_literalQuery_collidingQueryParamsEntriesAreDropped() throws {
        let operation = HTTPBindingsClient.literalQueryOperation
        let input = LiteralQueryInput(
            name: "n",
            params: ["x-id": "dropped", "uploads": "dropped", "Kept": "yes"]
        )

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(subject.queryItems, [
            URIQueryItem(name: "x-id", value: "Literal"),
            URIQueryItem(name: "uploads", value: nil),
            URIQueryItem(name: "Kept", value: "yes"),
        ])
    }

    // Query items are the same no matter how many times they are read.
    func test_literalQuery_itemsAreStableAcrossReads() throws {
        let operation = HTTPBindingsClient.literalQueryOperation
        let input = LiteralQueryInput(name: "n", words: ["a"])

        let subject = try HTTPBindingsSerializer(codec: TestCodec(), operation: operation)
        try input.serialize(subject)

        XCTAssertEqual(subject.queryItems, subject.queryItems)
        XCTAssertEqual(try subject.uri, try subject.uri)
    }
}
