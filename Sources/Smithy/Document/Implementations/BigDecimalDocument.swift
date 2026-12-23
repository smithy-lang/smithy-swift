//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

@_spi(SmithyDocumentImpl)
public struct BigDecimalDocument: SmithyDocument {
    public var type: ShapeType { .bigDecimal }
    let value: BigDecimal

    public init(value: BigDecimal) {
        self.value = value
    }

    public func asByte() throws -> Int8 {
        guard let byte = Int8(try wholeNumber(for: "byte")) else {
            throw DocumentError.numberOverflow("BigDecimal \(value) overflows byte")
        }
        return byte
    }

    public func asShort() throws -> Int16 {
        guard let short = Int16(try wholeNumber(for: "short")) else {
            throw DocumentError.numberOverflow("BigDecimal \(value) overflows short")
        }
        return short
    }

    public func asInteger() throws -> Int {
        guard let int = Int(try wholeNumber(for: "int")) else {
            throw DocumentError.numberOverflow("BigDecimal \(value) overflows int")
        }
        return int
    }

    public func asLong() throws -> Int64 {
        guard let long = Int64(try wholeNumber(for: "long")) else {
            throw DocumentError.numberOverflow("BigDecimal \(value) overflows long")
        }
        return long
    }

    public func asFloat() throws -> Float {
        guard let float = Float(exactly: try double()) else {
            throw DocumentError.numberOverflow("BigDecimal \(value) overflows float")
        }
        return float
    }

    public func asDouble() throws -> Double {
        try double()
    }

    public func asBigInteger() throws -> Int64 {
        guard let long = Int64(exactly: try double().rounded(.towardZero)) else {
            throw DocumentError.numberOverflow("BigDecimal \(value) overflows bigInteger")
        }
        return long
    }

    public func asBigDecimal() throws -> Double {
        try double()
    }

    public func asBigIntegerValue() throws -> BigInteger {
        try BigInteger(try wholeNumber(for: "bigInteger"))
    }

    public func asBigDecimalValue() throws -> BigDecimal {
        value
    }

    private func wholeNumber(for target: String) throws -> String {
        guard let text = value.wholeNumberText() else {
            throw DocumentError.numberOverflow("BigDecimal \(value) is not a whole number that fits \(target)")
        }
        return text
    }

    // A number beyond the range of a Double would round to infinity
    private func double() throws -> Double {
        guard let double = Double(value.description), double.isFinite else {
            throw DocumentError.numberOverflow("BigDecimal \(value) overflows double")
        }
        return double
    }
}
