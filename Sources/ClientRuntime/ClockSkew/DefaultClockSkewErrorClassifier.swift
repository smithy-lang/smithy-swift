//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

public enum DefaultClockSkewErrorClassifier {

    /// The default classifier does not treat any error as clock skew related.
    public static func classifier() -> ClockSkewErrorClassifier {
        return { _ in false }
    }
}
