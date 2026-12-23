//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

/// Parsing shared by `BigInteger` and `BigDecimal`.
///
/// Parsing works on the string's UTF-8 bytes in place.  The canonical text of a number is written in one
/// allocation, or none when the input is already canonical.
enum BigNumberText {

    typealias Bytes = Slice<UnsafeBufferPointer<UInt8>>

    /// The most digits a magnitude may have.  `2^16384` has this many digits, so a magnitude of this length must
    /// also be compared against it.
    static let maxDigits = 4933

    static let zero = UInt8(ascii: "0")
    static let minus = UInt8(ascii: "-")

    /// Runs `body` on the UTF-8 bytes of `string`, which are made contiguous first if they aren't.
    static func withUTF8<Result>(
        _ string: String,
        _ body: (UnsafeBufferPointer<UInt8>) throws -> Result
    ) rethrows -> Result {
        var string = string
        return try string.withUTF8(body)
    }

    /// The canonical text of the magnitude made of `whole` followed by `fraction`, with `-` in front if
    /// `isNegative`: leading zeros are trimmed from `whole`, and from `fraction` too when `whole` is all zeros, and
    /// zero is `"0"`, never negative.  Returns `nil` if the magnitude is not below `2^16384`.
    static func canonicalText(isNegative: Bool, whole: Bytes, fraction: Bytes) -> String? {
        let whole = whole.drop { $0 == zero }
        let fraction = whole.isEmpty ? fraction.drop { $0 == zero } : fraction
        let count = whole.count + fraction.count
        guard count <= maxDigits else { return nil }
        guard count > 0 else { return "0" }
        if count == maxDigits, !isBelowLimit(whole, fraction) { return nil }

        let signCount = isNegative ? 1 : 0
        return String(unsafeUninitializedCapacity: signCount + count) { buffer in
            if isNegative { buffer[0] = minus }
            var end = UnsafeMutableBufferPointer(rebasing: buffer[signCount...]).initialize(from: whole).1 + signCount
            end = UnsafeMutableBufferPointer(rebasing: buffer[end...]).initialize(from: fraction).1 + end
            return end
        }
    }

    /// Whether the 4,933 digits of `whole` followed by `fraction` are below `2^16384`.
    private static func isBelowLimit(_ whole: Bytes, _ fraction: Bytes) -> Bool {
        var limit = twoToThe16384.makeIterator()
        for part in [whole, fraction] {
            for digit in part {
                let limitDigit = limit.next()!
                if digit != limitDigit { return digit < limitDigit }
            }
        }
        return false
    }

    /// The base-10 digits of `2^16384`, the smallest magnitude that is out of range.
    static let twoToThe16384: [UInt8] = {
        // Little-endian limbs of base 10^9.  Multiply 1 by 2^32, 512 times.
        let base: UInt64 = 1_000_000_000
        var limbs: [UInt64] = [1]
        for _ in 0..<512 {
            var carry: UInt64 = 0
            for index in limbs.indices {
                let product = (limbs[index] << 32) + carry
                limbs[index] = product % base
                carry = product / base
            }
            while carry > 0 {
                limbs.append(carry % base)
                carry /= base
            }
        }
        var text = String(limbs[limbs.count - 1])
        for limb in limbs.dropLast().reversed() {
            let chunk = String(limb)
            text += String(repeating: "0", count: 9 - chunk.count) + chunk
        }
        return Array(text.utf8)
    }()

    /// Reads the parts of a number from UTF-8 bytes.
    struct Scanner {
        private let bytes: UnsafeBufferPointer<UInt8>
        private var position = 0

        init(_ bytes: UnsafeBufferPointer<UInt8>) {
            self.bytes = bytes
        }

        var isAtEnd: Bool { position == bytes.count }

        /// Consumes `byte` if it is next, and returns whether it did.
        mutating func take(_ byte: UInt8) -> Bool {
            guard position < bytes.count, bytes[position] == byte else { return false }
            position += 1
            return true
        }

        /// Consumes an optional `-` or `+`, and returns whether it was `-`.
        mutating func takeSign() -> Bool {
            if take(minus) { return true }
            _ = take(UInt8(ascii: "+"))
            return false
        }

        /// Consumes the ASCII digits that come next, which may be none.
        mutating func takeDigits() -> Bytes {
            let start = position
            while position < bytes.count, bytes[position] >= zero, bytes[position] <= UInt8(ascii: "9") {
                position += 1
            }
            return bytes[start..<position]
        }
    }
}
