//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

/// Parsing shared by `BigInteger` and `BigDecimal`.
enum BigNumberText {

    /// The most digits a magnitude may have.  `2^16384` has this many digits, so a magnitude of this length must
    /// also be compared against it.
    static let maxDigits = 4933

    private static let zero = UInt8(ascii: "0")

    /// Joins `whole` and `fraction` into the digits of one magnitude, without leading zeros.  Leading zeros are
    /// trimmed from `whole`, and from `fraction` too when `whole` is all zeros.  Returns `"0"` for zero, and `nil`
    /// if the magnitude is not below `2^16384`.
    static func canonicalDigits(whole: ArraySlice<UInt8>, fraction: ArraySlice<UInt8>) -> String? {
        let whole = whole.drop { $0 == zero }
        let fraction = whole.isEmpty ? fraction.drop { $0 == zero } : fraction
        let count = whole.count + fraction.count
        guard count <= maxDigits else { return nil }
        guard count > 0 else { return "0" }
        let digits = Array(whole) + fraction
        if count == maxDigits, !digits.lexicographicallyPrecedes(twoToThe16384) {
            return nil
        }
        // The bytes are all ASCII digits, so decoding them can't fail
        // swiftlint:disable:next optional_data_string_conversion
        return String(decoding: digits, as: UTF8.self)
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

    /// Reads the parts of a number from the UTF-8 bytes of a string.
    struct Scanner {
        private let bytes: [UInt8]
        private var position = 0

        init(_ string: String) {
            self.bytes = Array(string.utf8)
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
            if take(UInt8(ascii: "-")) { return true }
            _ = take(UInt8(ascii: "+"))
            return false
        }

        /// Consumes the ASCII digits that come next, which may be none.
        mutating func takeDigits() -> ArraySlice<UInt8> {
            let start = position
            while position < bytes.count, bytes[position] >= UInt8(ascii: "0"), bytes[position] <= UInt8(ascii: "9") {
                position += 1
            }
            return bytes[start..<position]
        }
    }
}
