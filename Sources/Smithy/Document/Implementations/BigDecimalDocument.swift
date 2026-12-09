//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

@_spi(SmithyDocumentImpl)
public struct BigDecimalDocument: SmithyDocument {
    public var type: ShapeType { .bigDecimal }

    /// The closest `Double`, which the narrower accessors use.
    let value: Double

    /// The exact value, or `nil` if the document was made from a `Double` that is NaN or infinite.
    let decimal: BigDecimal?

    public init(value: Double) {
        self.value = value
        self.decimal = try? BigDecimal(double: value)
    }

    public init(value: BigDecimal) {
        self.value = Double(value.description) ?? .nan
        self.decimal = value
    }

    public func asByte() throws -> Int8 {
        guard let byte = Int8(exactly: value) else {
            throw DocumentError.numberOverflow("BigDecimal \(value) overflows byte")
        }
        return byte
    }

    public func asShort() throws -> Int16 {
        guard let short = Int16(exactly: value) else {
            throw DocumentError.numberOverflow("BigDecimal \(value) overflows short")
        }
        return short
    }

    public func asInteger() throws -> Int {
        guard let int = Int(exactly: value) else {
            throw DocumentError.numberOverflow("BigDecimal \(value) overflows int")
        }
        return int
    }

    public func asLong() throws -> Int64 {
        guard let long = Int64(exactly: value) else {
            throw DocumentError.numberOverflow("BigDecimal \(value) overflows long")
        }
        return long
    }

    public func asFloat() throws -> Float {
        guard let float = Float(exactly: value) else {
            throw DocumentError.numberOverflow("BigDecimal \(value) overflows float")
        }
        return float
    }

    public func asDouble() throws -> Double {
        value
    }

    public func asBigInteger() throws -> Int64 {
        guard value.isFinite, let long = Int64(exactly: value.rounded(.towardZero)) else {
            throw DocumentError.numberOverflow("BigDecimal \(value) overflows bigInteger")
        }
        return long
    }

    public func asBigDecimal() throws -> Double {
        value
    }

    public func asBigIntegerValue() throws -> BigInteger {
        guard let text = decimal?.wholeNumberText() else {
            throw DocumentError.numberOverflow("BigDecimal \(value) is not a whole number")
        }
        return try BigInteger(text)
    }

    public func asBigDecimalValue() throws -> BigDecimal {
        guard let decimal else {
            throw DocumentError.numberOverflow("BigDecimal \(value) is not a finite number")
        }
        return decimal
    }
}
