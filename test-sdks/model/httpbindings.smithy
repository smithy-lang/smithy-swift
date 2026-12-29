$version: "2.0"

namespace smithy.swift.tests.HTTPBindings

use aws.protocols#restJson1

@restJson1
service HTTPBindings {
    version: "2024-11-14"
    operations: [
        AllUnboundMembers
        AllBoundMembers
        QueryAndQueryParams
        ScalarQueryAndQueryParams
        LiteralQuery
        VerbatimLiteralQuery
        RequiredQuery
        HeaderAndPrefixHeaders
        AllBoundResponseMembers
    ]
}

@http(method: "PUT", uri: "/AllUnboundMembers")
operation AllUnboundMembers {
    input: AllUnboundMembersInput
}

structure AllUnboundMembersInput {
    a: String
    b: Integer
    c: Boolean
}

@http(method: "PUT", uri: "/AllBoundMembers/{a}/")
operation AllBoundMembers {
    input: AllBoundMembersInput
}

structure AllBoundMembersInput {
    @httpLabel
    @required
    a: String

    @httpQuery("b")
    b: Integer

    @httpHeader("X-C")
    c: Boolean
}

// A list-valued `@httpQuery` binding alongside an `@httpQueryParams` map, so that the merge of
// explicit query items with query-params entries can be exercised (including name collisions).
@http(method: "GET", uri: "/QueryAndQueryParams")
operation QueryAndQueryParams {
    input: QueryAndQueryParamsInput
}

structure QueryAndQueryParamsInput {
    @httpQuery("Word")
    words: StringList

    @httpQueryParams
    params: StringMap
}

// A scalar `@httpQuery` binding alongside an `@httpQueryParams` map, for the scalar collision case.
@http(method: "GET", uri: "/ScalarQueryAndQueryParams")
operation ScalarQueryAndQueryParams {
    input: ScalarQueryAndQueryParamsInput
}

structure ScalarQueryAndQueryParamsInput {
    @httpQuery("Key")
    key: String

    @httpQueryParams
    params: StringMap
}

// Literal query string params in the `@http` URI, alongside a label, an explicit `@httpQuery`
// binding, and an `@httpQueryParams` map, so that the merge of all three sources of query items
// can be exercised.  A label is included so that the URI's query string is not confused with the
// path when labels are substituted.
@http(method: "GET", uri: "/LiteralQuery/{name}?x-id=Literal&uploads")
operation LiteralQuery {
    input: LiteralQueryInput
}

structure LiteralQueryInput {
    @httpLabel
    @required
    name: String

    @httpQuery("Word")
    words: StringList

    @httpQueryParams
    params: StringMap
}

// Literal query params whose names & values must be sent exactly as they appear in the model.
@http(method: "GET", uri: "/VerbatimLiteralQuery?plus=a+b&encoded=a%20b&flag")
operation VerbatimLiteralQuery {
    input: VerbatimLiteralQueryInput
}

structure VerbatimLiteralQueryInput {
    @httpHeader("X-A")
    a: String
}

// Required scalar & list `@httpQuery` bindings alongside an optional one, so that a request missing a
// required query item can be shown to fail.  The `@httpQueryParams` map can supply the same names, but
// that does not give the required members a value.
@http(method: "PUT", uri: "/RequiredQuery")
operation RequiredQuery {
    input: RequiredQueryInput
}

structure RequiredQueryInput {
    @httpQuery("Key")
    @required
    key: String

    @httpQuery("Optional")
    optional: String

    @httpQueryParams
    params: StringMap

    @httpQuery("Word")
    @required
    words: StringList
}

// An `@httpPrefixHeaders` map alongside an `@httpHeader` binding, so that the merge of explicit
// headers with prefix headers can be exercised, including a name collision.  An unbound member is
// included so that the prefix-bound member can be confirmed absent from the body.  The prefix is
// empty because a non-empty prefix must not overlap with an `@httpHeader` binding.
@http(method: "PUT", uri: "/HeaderAndPrefixHeaders")
operation HeaderAndPrefixHeaders {
    input: HeaderAndPrefixHeadersInput
}

structure HeaderAndPrefixHeadersInput {
    @httpPrefixHeaders("")
    prefixHeaders: StringMap

    @httpHeader("X-Specific")
    specific: String

    body: String
}

// An output structure with a member for every response binding, so that the deserializer selected
// for each of them can be exercised in one response.  The header-bound member is `@required` so
// that the deserialization of the body, which fills in a placeholder for a required member that
// the body omits, cannot displace the value carried by the header.
@http(method: "GET", uri: "/AllBoundResponseMembers")
operation AllBoundResponseMembers {
    output: AllBoundResponseMembersOutput
}

@output
structure AllBoundResponseMembersOutput {
    @httpHeader("X-Specific")
    @required
    specific: String

    @httpPrefixHeaders("X-Meta-")
    metadata: StringMap

    @httpResponseCode
    status: Integer

    body: String
}

list StringList {
    member: String
}

map StringMap {
    key: String
    value: String
}
