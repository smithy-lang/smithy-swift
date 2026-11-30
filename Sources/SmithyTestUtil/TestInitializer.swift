//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import struct AwsCommonRuntimeKit.CommonRuntimeKit

public enum TestInitializer {

    /// Initializes the CRT on first access.
    ///
    /// Swift initializes a static stored property lazily & exactly once, even when it is first accessed
    /// from several threads at the same time.
    private static let crtInitialized: Void = CommonRuntimeKit.initialize()

    /// Sets up the CRT for use by tests.
    ///
    /// The CRT is initialized only on the first call; this may be called any number of times, from any thread.
    public static func initialize() {
        crtInitialized
    }
}
