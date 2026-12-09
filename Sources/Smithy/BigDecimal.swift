//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

package import AwsCommonRuntimeKit

/// An immutable, arbitrary-precision decimal.
///
/// Scale is preserved: `"1.50"` is not equal to `"1.5"`.
///
/// Math operations are not supported. Use `toString()` to export the value to a library that does.
///
/// `AwsCommonRuntimeKit` declares a type with the same name. A file that imports both modules must qualify
/// the type, e.g. `Smithy.BigDecimal`.
public final class BigDecimal: Hashable, CustomStringConvertible, Sendable {
    package let crt: AwsCommonRuntimeKit.BigDecimal

    package init(crt: AwsCommonRuntimeKit.BigDecimal) {
        self.crt = crt
    }

    /// Parses a decimal number: an optional sign, digits, an optional fraction, and an optional exponent.
    /// The grammar is `["-" / "+"] [0-9]+ ["." [0-9]+] ["e" ["-" / "+"] [0-9]+]`. Whitespace is not accepted.
    public convenience init(_ string: String) throws {
        do {
            self.init(crt: try AwsCommonRuntimeKit.BigDecimal(string))
        } catch {
            throw ClientError.invalidValue("Invalid BigDecimal \"\(string)\": \(error)")
        }
    }

    /// Creates the decimal that is written the way `value` prints, e.g. `5.0` as `5` and `0.1` as `0.1`.
    /// Throws if `value` is not finite.
    package convenience init(double value: Double) throws {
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
        guard let text = try? toString() else { return nil }
        let pieces = text.split(separator: "e", maxSplits: 1)
        guard pieces.count == 2, let exponent = Int64(pieces[1]) else { return nil }
        let isNegative = pieces[0].hasPrefix("-")
        let digits = pieces[0].drop { $0 == "-" || $0 == "+" }
        guard let lastNonZero = digits.lastIndex(where: { $0 != "0" }) else { return (false, "0", 0) }
        let trailingZeros = Int64(digits.distance(from: lastNonZero, to: digits.endIndex) - 1)
        guard exponent <= Int64.max - trailingZeros else { return nil }
        return (isNegative, String(digits[...lastNonZero]), exponent + trailingZeros)
    }

    /// The base-10 representation.
    public func toString() throws -> String {
        do {
            return try crt.toString()
        } catch {
            throw ClientError.invalidValue("Could not convert BigDecimal to string: \(error)")
        }
    }

    public var description: String { crt.description }

    public static func == (lhs: BigDecimal, rhs: BigDecimal) -> Bool {
        lhs.crt == rhs.crt
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(crt.description)
    }
}
