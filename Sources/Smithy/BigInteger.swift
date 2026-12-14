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
public struct BigInteger: Hashable, CustomStringConvertible, Sendable {

    /// The canonical text: `-` for a negative value, then the digits without leading zeros.  Zero is `"0"`.
    ///
    /// Every value is stored in this one form, so the synthesized `==` and `hash(into:)` compare numerically.
    let text: String

    /// Whether the value is below zero.  Zero is never negative.
    var isNegative: Bool { text.utf8.first == BigNumberText.minus }

    /// The base-10 digits of the magnitude, without leading zeros.
    var digits: Substring { isNegative ? text.dropFirst() : text[...] }

    /// Creates a value from text that is already canonical: an optional `-`, then digits without leading zeros,
    /// with zero written `"0"`, and a magnitude below `2^16384`.  The text is not checked, so use this only for text
    /// from a source that guarantees it, such as `AwsCommonRuntimeKit.BigInteger.toString()`.
    package init(canonicalText: String) {
        self.text = canonicalText
    }

    /// Parses a base-10 integer. The grammar is `["-" / "+"] [0-9]+`. Whitespace is not accepted.
    public init(_ string: String) throws {
        func invalid(_ reason: String) -> Error {
            ClientError.invalidValue("Invalid BigInteger \"\(string)\": \(reason)")
        }
        let rewritten = try BigNumberText.withUTF8(string) { bytes -> String? in
            let hasPlus = bytes.first == UInt8(ascii: "+")
            var scanner = BigNumberText.Scanner(bytes)
            let isNegative = scanner.takeSign()
            let digits = scanner.takeDigits()
            guard !digits.isEmpty, scanner.isAtEnd else { throw invalid("not a base-10 integer") }

            // Text that is already canonical is kept as is, without a copy.
            let hasLeadingZero = digits.count > 1 && digits.first == BigNumberText.zero
            let isNegativeZero = isNegative && digits.count == 1 && digits.first == BigNumberText.zero
            if !hasPlus, !hasLeadingZero, !isNegativeZero, digits.count < BigNumberText.maxDigits { return nil }

            guard let text = BigNumberText.canonicalText(isNegative: isNegative, whole: digits, fraction: bytes[0..<0])
            else { throw invalid("magnitude is not below 2^16384") }
            return text
        }
        self.text = rewritten ?? string
    }

    /// The base-10 representation.
    public func toString() throws -> String {
        description
    }

    public var description: String { text }
}
