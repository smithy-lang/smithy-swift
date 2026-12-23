//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import class Foundation.NSLock
import struct Foundation.TimeInterval

/// The observed difference between the service's clock and the client's clock (`ClientSkew` in the
/// Clock Skew Correction SEP).
///
/// One instance is owned by each service client and shared by every operation on that client.
/// A positive value means the service clock is ahead of the client clock.
public final class ClientSkew: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: TimeInterval

    public init(_ initialValue: TimeInterval = 0.0) {
        self.storage = initialValue
    }

    public var value: TimeInterval {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            storage = newValue
        }
    }
}
