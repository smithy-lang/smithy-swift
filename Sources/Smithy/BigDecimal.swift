//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

/// An immutable, arbitrary-precision decimal, with value `mantissa * 10^exponent`.
///
/// Scale is preserved: `"1.50"` is mantissa 150 and exponent -2, and is not equal to `"1.5"`.
///
/// Math operations are not supported. Use `toString()` to export the value to a library that does.
///
/// The mantissa has the same limit as a `BigInteger`, and the exponent is an `Int64`.
///
/// `AwsCommonRuntimeKit` declares a type with the same name. A file that imports both modules must qualify
/// the type, e.g. `Smithy.BigDecimal`.
public struct BigDecimal: Hashable, CustomStringConvertible, Sendable {

    /// The significant digits and sign.  Trailing zeros are kept, since they make up the scale.
    let mantissa: BigInteger

    /// The power of ten that the mantissa is multiplied by.
    let exponent: Int64

    private init(mantissa: BigInteger, exponent: Int64) {
        self.mantissa = mantissa
        self.exponent = exponent
    }

    /// Creates a value from text in the form `toString()` writes: canonical `BigInteger` text for the mantissa, then
    /// `e`, then the exponent.  The mantissa is not checked, so use this only for text from a source that guarantees
    /// it, such as `AwsCommonRuntimeKit.BigDecimal.toString()`.  Returns `nil` if the text has no exponent.
    package init?(canonicalText text: String) {
        let utf8 = text.utf8
        guard let separator = utf8.lastIndex(of: UInt8(ascii: "e")),
              let exponent = Int64(text[utf8.index(after: separator)...]) else { return nil }
        self.init(mantissa: BigInteger(canonicalText: String(text[..<separator])), exponent: exponent)
    }

    /// Parses a decimal number: an optional sign, digits, an optional fraction, and an optional exponent.
    /// The grammar is `["-" / "+"] [0-9]+ ["." [0-9]+] [("e" / "E") ["-" / "+"] [0-9]+]`. Whitespace is not
    /// accepted.  Throws if the input is malformed, if the exponent does not fit in an `Int64`, or if the mantissa
    /// is out of range.
    public init(_ string: String) throws {
        func invalid(_ reason: String) -> Error {
            ClientError.invalidValue("Invalid BigDecimal \"\(string)\": \(reason)")
        }
        let (mantissa, exponent) = try BigNumberText.withUTF8(string) { bytes -> (String, Int64) in
            var scanner = BigNumberText.Scanner(bytes)
            let isNegative = scanner.takeSign()
            let whole = scanner.takeDigits()
            guard !whole.isEmpty else { throw invalid("not a decimal number") }

            var fraction = bytes[0..<0]
            if scanner.take(UInt8(ascii: ".")) {
                fraction = scanner.takeDigits()
                guard !fraction.isEmpty else { throw invalid("not a decimal number") }
            }

            var exponent: Int64 = 0
            if scanner.take(UInt8(ascii: "e")) || scanner.take(UInt8(ascii: "E")) {
                let isExponentNegative = scanner.takeSign()
                let exponentDigits = scanner.takeDigits()
                guard !exponentDigits.isEmpty, scanner.isAtEnd else { throw invalid("not a decimal number") }
                var magnitude: UInt64 = 0
                for digit in exponentDigits {
                    let (shifted, shiftOverflow) = magnitude.multipliedReportingOverflow(by: 10)
                    let (sum, sumOverflow) = shifted.addingReportingOverflow(UInt64(digit - BigNumberText.zero))
                    guard !shiftOverflow, !sumOverflow else { throw invalid("the exponent does not fit in an Int64") }
                    magnitude = sum
                }
                if isExponentNegative, magnitude == UInt64(Int64.max) + 1 {
                    exponent = .min
                } else if magnitude > UInt64(Int64.max) {
                    throw invalid("the exponent does not fit in an Int64")
                } else {
                    exponent = isExponentNegative ? -Int64(magnitude) : Int64(magnitude)
                }
            } else if !scanner.isAtEnd {
                throw invalid("not a decimal number")
            }

            // The digits after the decimal point are moved into the mantissa, so the exponent goes down by as many.
            guard exponent >= Int64.min + Int64(fraction.count) else {
                throw invalid("the exponent does not fit in an Int64")
            }
            exponent -= Int64(fraction.count)

            guard let mantissa = BigNumberText.canonicalText(isNegative: isNegative, whole: whole, fraction: fraction)
            else { throw invalid("the mantissa is not below 2^16384") }
            return (mantissa, exponent)
        }
        self.init(mantissa: BigInteger(canonicalText: mantissa), exponent: exponent)
    }

    /// Creates the decimal that is written the way `value` prints, e.g. `5.0` as `5` and `0.1` as `0.1`.
    /// Throws if `value` is not finite.
    package init(double value: Double) throws {
        guard value.isFinite else {
            throw ClientError.invalidValue("\(value) is not a finite number")
        }
        let text = "\(value)"
        try self.init(text.hasSuffix(".0") ? String(text.dropLast(2)) : text)
    }

    /// The digits of this value if it is a whole number, or `nil` if it isn't or has too many digits to expand.
    package func wholeNumberText() -> String? {
        guard let parts = parts() else { return nil }
        var digits = parts.digits
        if parts.exponent >= 0 {
            guard parts.exponent <= 4300 else { return nil }
            digits += String(repeating: "0", count: Int(parts.exponent))
        } else {
            let drop = Int(clamping: -parts.exponent)
            guard drop <= digits.count, digits.suffix(drop).allSatisfy({ $0 == "0" }) else { return nil }
            digits = String(digits.dropLast(drop))
        }
        return (parts.isNegative && digits != "0" ? "-" : "") + digits
    }

    /// Whether `other` is the same number, regardless of scale, so that `1.50` is equal to `1.5`.
    package func isNumericallyEqual(to other: BigDecimal) -> Bool {
        guard let lhs = parts(), let rhs = other.parts() else { return false }
        return lhs.isNegative == rhs.isNegative && lhs.digits == rhs.digits && lhs.exponent == rhs.exponent
    }

    /// The sign, significant digits and exponent of this value, with trailing zeros moved into the exponent.
    private func parts() -> (isNegative: Bool, digits: String, exponent: Int64)? {
        let digits = mantissa.digits
        let utf8 = digits.utf8
        guard let lastNonZero = utf8.lastIndex(where: { $0 != BigNumberText.zero }) else { return (false, "0", 0) }
        let trailingZeros = Int64(utf8.distance(from: lastNonZero, to: utf8.endIndex) - 1)
        guard exponent <= Int64.max - trailingZeros else { return nil }
        return (mantissa.isNegative, String(digits[...lastNonZero]), exponent + trailingZeros)
    }

    /// The value as Java's `BigDecimal.toString()` writes it, for example `"1.50"`, `"0.001"` or `"1.5E+12"`.
    ///
    /// Plain notation is used when the exponent is not positive and the most significant digit is no more than six
    /// places right of the decimal point; otherwise the value is written in scientific notation.  Either way the
    /// scale is kept, so parsing the text gives back the same mantissa and exponent.
    package func decimalString() -> String {
        let digits = mantissa.digits
        let sign = mantissa.isNegative ? "-" : ""
        guard exponent != 0 else { return sign + digits }

        let digitCount = Int64(digits.count)
        if exponent < 0, exponent >= -digitCount - 5 {
            let fractionCount = Int(-exponent)
            guard fractionCount < digits.count else {
                return sign + "0." + String(repeating: "0", count: fractionCount - digits.count) + digits
            }
            let point = digits.index(digits.endIndex, offsetBy: -fractionCount)
            return sign + digits[..<point] + "." + digits[point...]
        }

        let (adjusted, overflow) = exponent.addingReportingOverflow(digitCount - 1)
        guard !overflow else { return sign + digits + "E+\(exponent)" }
        let fraction = digits.count > 1 ? "." + digits.dropFirst() : ""
        return sign + digits.prefix(1) + fraction + "E" + (adjusted >= 0 ? "+" : "") + "\(adjusted)"
    }

    /// The representation `<mantissa>e<exponent>`, for example `"12345e-2"`.
    public func toString() throws -> String {
        description
    }

    public var description: String { "\(mantissa.text)e\(exponent)" }
}
