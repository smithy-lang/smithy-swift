//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

/// The grammars that `rpcv2Json` requires of `bigInteger` and `bigDecimal` values sent as JSON strings.
///
/// See https://smithy.io/2.0/additional-specs/protocols/smithy-rpc-v2-json.html#numeric-type-serialization
enum BigNumberGrammar {

    /// Whether `text` matches `["-"] ("0" / %x31-39 *DIGIT)`.
    static func isBigInteger(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        return integerLength(bytes) == bytes.count
    }

    /// Whether `text` matches `big-integer ["." 1*DIGIT] [("e" / "E") ["+" / "-"] 1*DIGIT]`.
    static func isBigDecimal(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard var index = integerLength(bytes) else { return false }

        if index < bytes.count, bytes[index] == UInt8(ascii: ".") {
            index += 1
            guard let end = digitsEnd(bytes, from: index) else { return false }
            index = end
        }

        if index < bytes.count, bytes[index] == UInt8(ascii: "e") || bytes[index] == UInt8(ascii: "E") {
            index += 1
            if index < bytes.count, bytes[index] == UInt8(ascii: "+") || bytes[index] == UInt8(ascii: "-") {
                index += 1
            }
            guard let end = digitsEnd(bytes, from: index) else { return false }
            index = end
        }

        return index == bytes.count
    }

    /// The length of the `big-integer` at the start of `bytes`, or `nil` if there isn't one.
    private static func integerLength(_ bytes: [UInt8]) -> Int? {
        var index = 0
        if index < bytes.count, bytes[index] == UInt8(ascii: "-") {
            index += 1
        }
        guard index < bytes.count, isDigit(bytes[index]) else { return nil }
        if bytes[index] == UInt8(ascii: "0") {
            return index + 1
        }
        return digitsEnd(bytes, from: index)
    }

    /// The index after the run of one or more digits that starts at `start`, or `nil` if there is no digit there.
    private static func digitsEnd(_ bytes: [UInt8], from start: Int) -> Int? {
        var index = start
        while index < bytes.count, isDigit(bytes[index]) {
            index += 1
        }
        return index > start ? index : nil
    }

    private static func isDigit(_ byte: UInt8) -> Bool {
        byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
    }
}
