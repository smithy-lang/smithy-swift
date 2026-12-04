//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import struct Foundation.TimeInterval
import struct Smithy.AttributeKey
import class Smithy.Context

public extension Context {

    /// The clock skew (`AttemptSkew` in the Clock Skew Correction SEP) applied to the signing time of the
    /// current attempt of an operation.
    var attemptClockSkew: TimeInterval? {
        get { get(key: attemptClockSkewKey) }
        set { set(key: attemptClockSkewKey, value: newValue) }
    }
}

private let attemptClockSkewKey = AttributeKey<TimeInterval>(name: "attemptClockSkewKey")
