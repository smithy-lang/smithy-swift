//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

/// An immutable, arbitrary-precision signed integer.
///
/// Math operations are not supported. Use `toString()` to export the value to a library that does.
///
/// The magnitude is limited to `|v| < 2^16384`, which is at most 4,933 decimal digits.
///
/// `AwsCommonRuntimeKit` declares a type with the same name. A file that imports both modules must qualify
/// the type, e.g. `Smithy.BigInteger`.
public final class BigInteger: Hashable, CustomStringConvertible, Sendable {

    /// Whether the value is below zero.  Zero is never negative.
    let isNegative: Bool

    /// The base-10 digits of the magnitude, without leading zeros.  Zero is `"0"`.
    let digits: String

    /// Creates a value from digits that are already in canonical form.
    init(isNegative: Bool, canonicalDigits: String) {
        self.isNegative = isNegative && canonicalDigits != "0"
        self.digits = canonicalDigits
    }

    /// Parses a base-10 integer. The grammar is `["-" / "+"] [0-9]+`. Whitespace is not accepted.
    public convenience init(_ string: String) throws {
        var scanner = BigNumberText.Scanner(string)
        let isNegative = scanner.takeSign()
        let digits = scanner.takeDigits()
        guard !digits.isEmpty, scanner.isAtEnd else {
            throw ClientError.invalidValue("Invalid BigInteger \"\(string)\": not a base-10 integer")
        }
        guard let canonical = BigNumberText.canonicalDigits(whole: digits, fraction: []) else {
            throw ClientError.invalidValue("Invalid BigInteger \"\(string)\": magnitude is not below 2^16384")
        }
        self.init(isNegative: isNegative, canonicalDigits: canonical)
    }

    /// The base-10 representation.
    public func toString() throws -> String {
        description
    }

    public var description: String { isNegative ? "-" + digits : digits }

    /// Numeric equality.
    public static func == (lhs: BigInteger, rhs: BigInteger) -> Bool {
        lhs.isNegative == rhs.isNegative && lhs.digits == rhs.digits
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(isNegative)
        hasher.combine(digits)
    }
}
