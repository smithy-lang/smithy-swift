//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

@_spi(SchemaBasedSerde)
import AWSJSONTestSDK
@_spi(SchemaBasedSerde)
import Smithy
@_spi(SchemaBasedSerde)
import SmithyJSON
@_spi(SchemaBasedSerde)
import SmithySerialization
import XCTest

/// Tests the parsing of JSON bytes by the JSON deserializer.
final class JSONParsingTests: XCTestCase {

    private func deserialize(_ json: String) throws -> SerdeOperationOutput {
        try deserialize(Data(json.utf8))
    }

    private func deserialize(_ data: Data) throws -> SerdeOperationOutput {
        try SerdeOperationOutput.deserialize(Deserializer(usesJSONNameTrait: false, data: data))
    }

    // MARK: - Structure

    func test_emptyData_readsAsEmptyObject() throws {
        let output = try deserialize(Data())
        XCTAssertNil(output.string)
        XCTAssertNil(output.structure)
    }

    func test_whitespace_isAllowedBetweenAllTokens() throws {
        let json = " \n\t{ \r\n\"structure\" :\t{ \"a\" : \"x\" , \"b\" : 1 , \"c\" : true } ,"
            + " \"list\" : [ 1 , 2 ] , \"map\" : { \"k\" : 3 } } \n "
        let output = try deserialize(json)
        XCTAssertEqual(output.structure?.a, "x")
        XCTAssertEqual(output.structure?.b, 1)
        XCTAssertEqual(output.structure?.c, true)
        XCTAssertEqual(output.list, [1, 2])
        XCTAssertEqual(output.map, ["k": 3])
    }

    func test_members_areMatchedInAnyOrder() throws {
        let output = try deserialize(#"{"structure":{"c":false,"b":2,"a":"y"},"string":"s"}"#)
        XCTAssertEqual(output.structure?.a, "y")
        XCTAssertEqual(output.structure?.b, 2)
        XCTAssertEqual(output.structure?.c, false)
        XCTAssertEqual(output.string, "s")
    }

    func test_unknownMembers_areSkipped() throws {
        let json = #"""
        {"unknown1":{"a":[1,2,{"b":null}],"c":"\"}"},"string":"s","unknown2":[[],{},"]",-1.5e3,true,false,null],
        "structure":{"z":1,"a":"x"},"unknown3":"x"}
        """#
        let output = try deserialize(json)
        XCTAssertEqual(output.string, "s")
        XCTAssertEqual(output.structure?.a, "x")
    }

    func test_nullMembers_areSkipped() throws {
        let output = try deserialize(#"{"string":null,"structure":null,"list":null,"double":null,"boolean":true}"#)
        XCTAssertNil(output.string)
        XCTAssertNil(output.structure)
        XCTAssertNil(output.list)
        XCTAssertNil(output.double)
        XCTAssertEqual(output.boolean, true)
    }

    func test_duplicateMembers_lastValueIsUsed() throws {
        let output = try deserialize(#"{"string":"first","string":"second"}"#)
        XCTAssertEqual(output.string, "second")
    }

    func test_escapedKey_matchesMember() throws {
        let output = try deserialize(#"{"\u0073tr\u0069ng":"s"}"#)
        XCTAssertEqual(output.string, "s")
    }

    func test_byteOrderMark_isSkipped() throws {
        let output = try deserialize(Data([0xEF, 0xBB, 0xBF] + Array(#"{"string":"s"}"#.utf8)))
        XCTAssertEqual(output.string, "s")
    }

    // MARK: - Union

    func test_union_readsKnownMember() throws {
        let output = try deserialize(#"{"union":{"y":5}}"#)
        guard case .y(5) = output.union else { return XCTFail("expected .y(5), got \(String(describing: output.union))") }
    }

    func test_union_unknownMemberIsSkipped() throws {
        let output = try deserialize(#"{"union":{"q":{"r":1}}}"#)
        guard case .sdkUnknown("") = output.union else { return XCTFail("expected .sdkUnknown") }
    }

    // MARK: - Strings

    func test_string_readsEscapes() throws {
        let output = try deserialize(#"{"string":"\"\\\/\b\f\n\r\t\u00e9\u20AC\ud83d\ude00"}"#)
        XCTAssertEqual(output.string, "\"\\/\u{08}\u{0C}\n\r\té€😀")
    }

    func test_string_readsUnescapedUTF8() throws {
        let output = try deserialize(#"{"string":"héllo wörld 😀"}"#)
        XCTAssertEqual(output.string, "héllo wörld 😀")
    }

    func test_string_readsCRLF() throws {
        let output = try deserialize(#"{"string":"a\r\nb"}"#)
        XCTAssertEqual(output.string, "a\r\nb")
    }

    func test_string_replacesUnpairedSurrogates() throws {
        let output = try deserialize(#"{"string":"a\ud83db\ude00c\ud83dA"}"#)
        XCTAssertEqual(output.string, "a\u{FFFD}b\u{FFFD}c\u{FFFD}A")
    }

    func test_string_throwsOnInvalidUTF8() {
        let data = Data(Array(#"{"string":""#.utf8) + [0xC3, 0x28] + Array(#""}"#.utf8))
        XCTAssertThrowsError(try deserialize(data))
    }

    func test_string_throwsOnInvalidUTF8InUnknownMember() {
        let data = Data(Array(#"{"unknown":""#.utf8) + [0xFF] + Array(#""}"#.utf8))
        XCTAssertThrowsError(try deserialize(data))
    }

    func test_string_throwsOnUnescapedControlCharacter() {
        XCTAssertThrowsError(try deserialize("{\"string\":\"a\nb\"}"))
    }

    func test_string_throwsOnInvalidEscape() {
        XCTAssertThrowsError(try deserialize(#"{"string":"\x"}"#))
        XCTAssertThrowsError(try deserialize(#"{"string":"\u12"}"#))
    }

    func test_blob_readsBase64() throws {
        let output = try deserialize(#"{"blob":"aGVsbG8="}"#)
        XCTAssertEqual(output.blob, Data("hello".utf8))
    }

    func test_blob_throwsOnInvalidBase64() {
        XCTAssertThrowsError(try deserialize(#"{"blob":"not base64!"}"#))
    }

    // MARK: - Numbers

    func test_integer_readsNegativeAndZero() throws {
        let output = try deserialize(#"{"list":[0,-1,-0,2147483647,-2147483648]}"#)
        XCTAssertEqual(output.list, [0, -1, 0, 2147483647, -2147483648])
    }

    func test_integer_truncatesFractionAndReadsExponent() throws {
        let output = try deserialize(#"{"list":[1.0,1.9,-1.9,1e2]}"#)
        XCTAssertEqual(output.list, [1, 1, -1, 100])
    }

    func test_integer_throwsOnOverflow() {
        XCTAssertThrowsError(try deserialize(#"{"list":[2147483648]}"#))
        XCTAssertThrowsError(try deserialize(#"{"list":[99999999999999999999]}"#))
    }

    func test_integer_throwsOnNonNumber() {
        XCTAssertThrowsError(try deserialize(#"{"list":["1"]}"#))
        XCTAssertThrowsError(try deserialize(#"{"list":[true]}"#))
    }

    func test_double_readsNumbers() throws {
        XCTAssertEqual(try deserialize(#"{"double":1.5}"#).double, 1.5)
        XCTAssertEqual(try deserialize(#"{"double":-2.5E-3}"#).double, -0.0025)
        XCTAssertEqual(try deserialize(#"{"double":1e+2}"#).double, 100.0)
        XCTAssertEqual(try deserialize(#"{"double":12345678901234567890}"#).double, 12345678901234567890.0)
        XCTAssertEqual(try deserialize(#"{"double":0.1}"#).double, 0.1)
    }

    func test_double_readsNonFiniteStrings() throws {
        XCTAssertEqual(try deserialize(#"{"double":"Infinity"}"#).double, .infinity)
        XCTAssertEqual(try deserialize(#"{"double":"-Infinity"}"#).double, -.infinity)
        XCTAssertEqual(try deserialize(#"{"double":"NaN"}"#).double?.isNaN, true)
        XCTAssertThrowsError(try deserialize(#"{"double":"nan"}"#))
    }

    func test_number_throwsOnInvalidNumbers() {
        for number in ["01", "1.", ".1", "-", "1e", "+1", "1.e1", "--1", "0x10"] {
            XCTAssertThrowsError(try deserialize(#"{"double":\#(number)}"#), number)
        }
    }

    // MARK: - Booleans

    func test_boolean_throwsOnInvalidLiteral() {
        XCTAssertThrowsError(try deserialize(#"{"boolean":tru}"#))
        XCTAssertThrowsError(try deserialize(#"{"boolean":nul}"#))
        XCTAssertThrowsError(try deserialize(#"{"boolean":1}"#))
    }

    // MARK: - Documents

    func test_document_readsAllTypes() throws {
        let output = try deserialize(#"{"document":{"s":"x","n":1.5,"b":true,"z":null,"l":[1,"a"],"o":{}}}"#)
        let map = try XCTUnwrap(output.document?.asStringMap())
        XCTAssertEqual(try map["s"]?.asString(), "x")
        XCTAssertEqual(try map["n"]?.asDouble(), 1.5)
        XCTAssertEqual(try map["b"]?.asBoolean(), true)
        XCTAssertEqual(map["z"]?.type, .structure)
        XCTAssertEqual(try map["l"]?.asList().count, 2)
        XCTAssertEqual(try map["o"]?.asStringMap().count, 0)
    }

    func test_document_throwsWhenNestingIsTooDeep() {
        let json = #"{"document":"# + String(repeating: "[", count: 600) + String(repeating: "]", count: 600) + "}"
        XCTAssertThrowsError(try deserialize(json))
    }

    func test_unknownMember_throwsWhenNestingIsTooDeep() {
        let json = #"{"unknown":"# + String(repeating: "[", count: 600) + String(repeating: "]", count: 600) + "}"
        XCTAssertThrowsError(try deserialize(json))
    }

    func test_document_allowsModerateNesting() throws {
        let json = #"{"document":"# + String(repeating: "[", count: 400) + String(repeating: "]", count: 400) + "}"
        XCTAssertNotNil(try deserialize(json).document)
    }

    // MARK: - Malformed JSON

    func test_malformedJSON_throws() {
        let malformed = [
            #"{"string":"s""#,             // unterminated object
            #"{"string":"s"#,              // unterminated string
            #"{"string" "s"}"#,            // missing colon
            #"{"string":"s",}"#,           // trailing comma
            #"{"string":"s" "double":1}"#, // missing comma
            #"{string:"s"}"#,              // unquoted key
            #"{"list":[1,2,]}"#,           // trailing comma in list
            #"{"list":[1 2]}"#,            // missing comma in list
            #"{"string":"s"} x"#,          // trailing data
            #"{"string":"s"}{}"#,          // trailing value
            #"{"unknown":[1,}"#,           // malformed unknown member
            #"[]"#,                        // not an object
            "   ",                         // whitespace only
        ]
        for json in malformed {
            XCTAssertThrowsError(try deserialize(json), json)
        }
    }

    // MARK: - containerSize

    func test_containerSize_returnsSizeOfTopLevelContainer() throws {
        XCTAssertEqual(try Deserializer(usesJSONNameTrait: false, data: Data(#"{"a":1,"b":[1,2]}"#.utf8)).containerSize, 2)
        XCTAssertEqual(try Deserializer(usesJSONNameTrait: false, data: Data(#"[1,{"a":2},[3]]"#.utf8)).containerSize, 3)
        XCTAssertEqual(try Deserializer(usesJSONNameTrait: false, data: Data(#"[]"#.utf8)).containerSize, 0)
        XCTAssertEqual(try Deserializer(usesJSONNameTrait: false, data: Data(#""s""#.utf8)).containerSize, -1)
    }

    func test_containerSize_returnsSizeOfNestedContainer() throws {
        let subject = try Deserializer(usesJSONNameTrait: false, data: Data(#"[[1,2,3],[]]"#.utf8))
        var sizes = [Int]()
        _ = try subject.readList(Prelude.stringSchema) { deserializer in
            sizes.append(deserializer.containerSize)
            return try deserializer.readList(Prelude.stringSchema) { try $0.readInteger(Prelude.integerSchema) }
        }
        XCTAssertEqual(sizes, [3, 0])
    }

    // MARK: - Reuse

    func test_deserializer_canBeReadMoreThanOnce() throws {
        let subject = try Deserializer(usesJSONNameTrait: false, data: Data(#"{"string":"s"}"#.utf8))
        XCTAssertEqual(try SerdeOperationOutput.deserialize(subject).string, "s")
        XCTAssertEqual(try SerdeOperationOutput.deserialize(subject).string, "s")
    }
}
