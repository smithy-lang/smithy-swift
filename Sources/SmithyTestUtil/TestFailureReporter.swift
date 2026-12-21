//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Testing

/// Reports test failures from the protocol test assertion logic.
struct TestFailureReporter {
    let report: (String) -> Void

    /// Reports failures as a Swift Testing `Issue`, at the passed source location.
    static func swiftTesting(_ sourceLocation: SourceLocation) -> TestFailureReporter {
        TestFailureReporter { Issue.record(Comment(rawValue: $0), sourceLocation: sourceLocation) }
    }

    func fail(_ message: String) {
        report(message)
    }

    func check(_ condition: Bool, _ message: @autoclosure () -> String) {
        if !condition { report(message()) }
    }

    func checkEqual<T: Equatable>(_ expected: T, _ actual: T, _ label: String) {
        if expected != actual {
            let expected = String(describing: expected)
            let actual = String(describing: actual)
            report("\(label) does not match.  Expected: \(expected)  Actual: \(actual)")
        }
    }
}
