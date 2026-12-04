//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

/// A closure that determines whether an error's code indicates that a failure may have been caused by clock skew.
///
/// The orchestrator retries an error that the classifier accepts only when the skew observed from the response
/// exceeds the skew detection threshold.
///
/// - Parameter error: The error that was returned by the server.
/// - Returns: `true` if the error is one of the codes that can result from clock skew.
public typealias ClockSkewErrorClassifier = @Sendable (_ error: Error) -> Bool
