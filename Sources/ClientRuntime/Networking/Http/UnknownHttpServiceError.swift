/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */

import SmithyHTTPAPI

/// General Service Error structure used when exact error could not be deduced from the `HTTPResponse`
public struct UnknownHTTPServiceError: ServiceError, HTTPError, Error {
    public var typeName: String?

    public var message: String?

    public var httpResponse: HTTPResponse

    /// The ID of the request that resulted in this error, if known.
    public var requestID: String?
}

extension UnknownHTTPServiceError {

    /// Creates an `UnknownHTTPServiceError` from a HTTP response.
    ///
    /// The error's request ID is read from the response headers.
    /// - Parameters:
    ///   - httpResponse: The `HTTPResponse` for this error.
    ///   - message: The message associated with this error. Defaults to `nil`.
    ///   - errorType: The error type associated with this error.  Defaults to `nil`.
    public init(httpResponse: HTTPResponse, message: String? = nil, typeName: String? = nil) {
        self.init(httpResponse: httpResponse, message: message, typeName: typeName, requestID: nil)
    }

    /// Creates an `UnknownHTTPServiceError` from a HTTP response and the request ID for it.
    /// - Parameters:
    ///   - httpResponse: The `HTTPResponse` for this error.
    ///   - message: The message associated with this error. Defaults to `nil`.
    ///   - typeName: The error type associated with this error.  Defaults to `nil`.
    ///   - requestID: The request ID for this error, i.e. one read from the error response body.  If `nil`, the
    ///     request ID is read from the response headers.
    public init(httpResponse: HTTPResponse, message: String? = nil, typeName: String? = nil, requestID: String?) {
        self.typeName = typeName
        self.httpResponse = httpResponse
        self.message = message
        self.requestID = requestID ?? httpResponse.requestID
    }
}

extension UnknownHTTPServiceError {

    public static func makeError<Base: BaseError>(
        baseError: Base
    ) throws -> Error {
        UnknownHTTPServiceError(
            httpResponse: baseError.httpResponse,
            message: baseError.message,
            typeName: baseError.code,
            requestID: baseError.requestID
        )
    }
}
