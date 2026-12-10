//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import AwsCommonRuntimeKit
import Smithy

// The CBOR codec is provided by aws-crt-swift, which has its own big number types.  Values are converted through
// their text form, which both implementations read and write identically and within the same limits.

extension Smithy.BigInteger {

    convenience init(crt: AwsCommonRuntimeKit.BigInteger) throws {
        try self.init(crt.toString())
    }

    func crt() throws -> AwsCommonRuntimeKit.BigInteger {
        try AwsCommonRuntimeKit.BigInteger(toString())
    }
}

extension Smithy.BigDecimal {

    convenience init(crt: AwsCommonRuntimeKit.BigDecimal) throws {
        try self.init(crt.toString())
    }

    func crt() throws -> AwsCommonRuntimeKit.BigDecimal {
        try AwsCommonRuntimeKit.BigDecimal(toString())
    }
}
