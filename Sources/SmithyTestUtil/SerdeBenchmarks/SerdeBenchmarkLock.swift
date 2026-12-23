//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

/// An async lock that lets only one serde benchmark run at a time.
///
/// Swift Testing runs suites in parallel, and serde benchmarks are spread across many suites.  Benchmarks
/// that run at the same time skew each other's timings, and their read-modify-write updates of the
/// benchmark report can overwrite each other.  Holding this lock for the whole benchmark prevents both.
actor SerdeBenchmarkLock {

    static let shared = SerdeBenchmarkLock()

    private var isLocked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// Waits until the lock is free, then takes it.
    func acquire() async {
        guard isLocked else {
            isLocked = true
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    /// Releases the lock, handing it to the next waiter, if any.
    func release() {
        if waiters.isEmpty {
            isLocked = false
        } else {
            waiters.removeFirst().resume()
        }
    }
}
