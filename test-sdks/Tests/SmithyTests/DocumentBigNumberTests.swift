//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import XCTest
@_spi(SmithyDocumentImpl) import Smithy

final class DocumentBigNumberTests: XCTestCase {

    private let beyondInt64 = "123456789012345678901234567890"

    // MARK: - BigIntegerDocument

    func test_bigIntegerDocument_holdsAValueBeyondInt64() throws {
        let document = Document(BigIntegerDocument(value: try BigInteger(beyondInt64)))

        XCTAssertEqual(try document.asBigIntegerValue(), try BigInteger(beyondInt64))
        XCTAssertEqual(try document.asBigDecimalValue(), try BigDecimal(beyondInt64))
        XCTAssertEqual(try document.asDouble(), 1.2345678901234568e29)
    }

    func test_bigIntegerDocument_throwsWhenANarrowerAccessorOverflows() throws {
        let document = Document(BigIntegerDocument(value: try BigInteger(beyondInt64)))

        XCTAssertThrowsError(try document.asLong())
        XCTAssertThrowsError(try document.asInteger())
        XCTAssertThrowsError(try document.asBigInteger())
    }

    func test_bigIntegerDocument_throwsReadingAValueBeyondDoubleAsADouble() throws {
        let document = Document(BigIntegerDocument(value: try BigInteger("1" + String(repeating: "0", count: 400))))

        XCTAssertThrowsError(try document.asDouble())
        XCTAssertThrowsError(try document.asFloat())
        XCTAssertThrowsError(try document.asBigDecimal())
    }

    func test_bigIntegerDocument_madeFromInt64_roundTrips() throws {
        let document = Document(BigIntegerDocument(value: Int64.min))

        XCTAssertEqual(try document.asLong(), Int64.min)
        XCTAssertEqual(try document.asBigInteger(), Int64.min)
        XCTAssertEqual(try document.asBigIntegerValue(), try BigInteger("-9223372036854775808"))
    }

    // MARK: - BigDecimalDocument

    func test_bigDecimalDocument_holdsMoreDigitsThanADouble() throws {
        let decimal = try BigDecimal("0.100000000000000000000001")
        let document = Document(BigDecimalDocument(value: decimal))

        XCTAssertEqual(try document.asBigDecimalValue(), decimal)
        XCTAssertEqual(try document.asDouble(), 0.1)
    }

    func test_bigDecimalDocument_readsAWholeNumberAsABigInteger() throws {
        XCTAssertEqual(
            try Document(BigDecimalDocument(value: try BigDecimal("1.5e30"))).asBigIntegerValue(),
            try BigInteger("1500000000000000000000000000000")
        )
        XCTAssertEqual(
            try Document(BigDecimalDocument(value: try BigDecimal("150.00"))).asBigIntegerValue(),
            try BigInteger("150")
        )
    }

    func test_bigDecimalDocument_throwsReadingAFractionAsABigInteger() throws {
        XCTAssertThrowsError(try Document(BigDecimalDocument(value: try BigDecimal("1.5"))).asBigIntegerValue())
    }

    // MARK: - Other documents

    func test_otherNumberDocuments_convertToBigNumbers() throws {
        XCTAssertEqual(try Document(LongDocument(value: -5)).asBigIntegerValue(), try BigInteger("-5"))
        XCTAssertEqual(try Document(IntegerDocument(value: 7)).asBigDecimalValue(), try BigDecimal("7"))
        XCTAssertEqual(try Document(DoubleDocument(value: 2.5)).asBigDecimalValue(), try BigDecimal("2.5"))
        XCTAssertEqual(try Document(DoubleDocument(value: 1e20)).asBigIntegerValue(), try BigInteger("100000000000000000000"))
    }

    func test_nonNumericDocument_throws() throws {
        XCTAssertThrowsError(try Document(StringDocument(value: "1")).asBigIntegerValue())
        XCTAssertThrowsError(try Document(StringDocument(value: "1")).asBigDecimalValue())
    }

    // MARK: - Equality

    func test_equality_comparesBigIntegersExactly() throws {
        let lhs = Document(BigIntegerDocument(value: try BigInteger(beyondInt64)))

        XCTAssertEqual(lhs, Document(BigIntegerDocument(value: try BigInteger(beyondInt64))))
        XCTAssertNotEqual(lhs, Document(BigIntegerDocument(value: try BigInteger("123456789012345678901234567891"))))
        XCTAssertEqual(Document(LongDocument(value: 5)), Document(BigIntegerDocument(value: 5)))
    }

    func test_bigDecimal_throwsForWholeNumberWhenExponentIsInt64Min() throws {
        let document = Document(BigDecimalDocument(value: try BigDecimal("1e\(Int64.min)")))

        XCTAssertThrowsError(try document.asInteger())
        XCTAssertThrowsError(try document.asBigIntegerValue())
    }

    func test_equality_comparesBigDecimalsWithManyTrailingZeros() throws {
        let zeros = String(repeating: "0", count: 3000)

        XCTAssertEqual(
            Document(BigDecimalDocument(value: try BigDecimal("1\(zeros).0"))),
            Document(BigDecimalDocument(value: try BigDecimal("1e3000")))
        )
    }

    func test_equality_comparesBigDecimalsByValueRegardlessOfScale() throws {
        let lhs = Document(BigDecimalDocument(value: try BigDecimal("1.50")))

        XCTAssertEqual(lhs, Document(BigDecimalDocument(value: try BigDecimal("1.5"))))
        XCTAssertEqual(lhs, Document(DoubleDocument(value: 1.5)))
        XCTAssertNotEqual(lhs, Document(BigDecimalDocument(value: try BigDecimal("1.51"))))
        XCTAssertNotEqual(
            Document(BigDecimalDocument(value: try BigDecimal("0.100000000000000000000001"))),
            Document(BigDecimalDocument(value: try BigDecimal("0.100000000000000000000002")))
        )
    }
}
