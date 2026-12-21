//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import AwsCommonRuntimeKit
import Smithy

// The CBOR codec is provided by aws-crt-swift, which has its own big number types.  Values are converted through
// their text form, which both implementations read and write identically and within the same limits.  CRT always
// writes canonical text, so it is used as is, without being parsed again.

extension Smithy.BigInteger {

    init(crt: AwsCommonRuntimeKit.BigInteger) throws {
        self.init(canonicalText: try crt.toString())
    }

    func crt() throws -> AwsCommonRuntimeKit.BigInteger {
        try AwsCommonRuntimeKit.BigInteger(toString())
    }
}

extension Smithy.BigDecimal {

    init(crt: AwsCommonRuntimeKit.BigDecimal) throws {
        let text = try crt.toString()
        if let value = Self(canonicalText: text) {
            self = value
        } else {
            try self.init(text)
        }
    }

    func crt() throws -> AwsCommonRuntimeKit.BigDecimal {
        try AwsCommonRuntimeKit.BigDecimal(toString())
    }
}
