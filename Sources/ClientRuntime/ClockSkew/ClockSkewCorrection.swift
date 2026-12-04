//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import struct Foundation.Date
import struct Foundation.TimeInterval
import SmithyHTTPAPI
@_spi(SmithyTimestamps) import struct SmithyTimestamps.TimestampFormatter

/// Clock skew calculations defined by the Clock Skew Correction SEP.
enum ClockSkewCorrection {

    /// The minimum absolute skew considered meaningful when deciding whether an error is clock skew related.
    static let detectionThreshold: TimeInterval = 4 * 60

    /// The longest a request may take before the skew measured from its response is discarded.
    static let maxTrustedRequestDuration: TimeInterval = 15 * 60

    /// Computes the candidate skew for one response.
    ///
    /// The candidate is the server's `Date` minus the client's raw time when the response was received.
    /// There is no candidate when the `Date` header is absent or unparseable, when the response was
    /// served from a cache (it has an `Age` header, whatever its value), or when the request took longer than
    /// `maxTrustedRequestDuration`.
    /// - Parameters:
    ///   - timeRequestSent: The client's time, without skew applied, when the request was sent.
    ///   - timeResponseReceived: The client's time, without skew applied, when the response was received.
    ///   - response: The response.
    /// - Returns: The candidate skew, or `nil` if there is none.
    static func candidateSkew(
        timeRequestSent: Date,
        timeResponseReceived: Date,
        response: HTTPResponse
    ) -> TimeInterval? {
        guard let dateHeader = response.headers.value(for: "Date"),
              let serverTime = TimestampFormatter(format: .httpDate).date(from: dateHeader) else {
            return nil
        }
        guard !response.headers.exists(name: "Age") else {
            return nil
        }
        guard timeResponseReceived.timeIntervalSince(timeRequestSent) <= maxTrustedRequestDuration else {
            return nil
        }
        return serverTime.timeIntervalSince(timeResponseReceived)
    }
}
