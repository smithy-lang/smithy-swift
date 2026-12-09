//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

@_spi(SmithyDocumentImpl)
public struct BigIntegerDocument: SmithyDocument {
    public var type: ShapeType { .bigInteger }
    let value: BigInteger

    public init(value: BigInteger) {
        self.value = value
    }

    public init(value: Int64) {
        // the digits of an Int64 are always a valid BigInteger
        // swiftlint:disable:next force_try
        self.value = try! BigInteger("\(value)")
    }

    public func asByte() throws -> Int8 {
        guard let byte = Int8(value.description) else {
            throw DocumentError.numberOverflow("BigInteger \(value) overflows byte")
        }
        return byte
    }

    public func asShort() throws -> Int16 {
        guard let short = Int16(value.description) else {
            throw DocumentError.numberOverflow("BigInteger \(value) overflows short")
        }
        return short
    }

    public func asInteger() throws -> Int {
        guard let int = Int(value.description) else {
            throw DocumentError.numberOverflow("BigInteger \(value) overflows int")
        }
        return int
    }

    public func asLong() throws -> Int64 {
        guard let long = Int64(value.description) else {
            throw DocumentError.numberOverflow("BigInteger \(value) overflows long")
        }
        return long
    }

    public func asFloat() throws -> Float {
        try float()
    }

    public func asDouble() throws -> Double {
        try double()
    }

    public func asBigInteger() throws -> Int64 {
        try asLong()
    }

    public func asBigDecimal() throws -> Double {
        try double()
    }

    public func asBigIntegerValue() throws -> BigInteger {
        value
    }

    public func asBigDecimalValue() throws -> BigDecimal {
        try BigDecimal(try value.toString())
    }

    // A number beyond the range of a Double rounds to infinity.
    private func double() throws -> Double {
        guard let double = Double(value.description) else {
            throw DocumentError.typeMismatch("BigInteger \(value) is not a number")
        }
        return double
    }

    private func float() throws -> Float {
        guard let float = Float(value.description) else {
            throw DocumentError.typeMismatch("BigInteger \(value) is not a number")
        }
        return float
    }
}
