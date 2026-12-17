/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */

import class SmithyHTTPAPI.HTTPResponse

/// The protocol with response info for an error that was received over HTTP/HTTPS.
///
/// Any error that is created or code-generated to be received over HTTP will conform
/// to this protocol.
public protocol HTTPError {

    /// The HTTP/HTTPS response that resulted in this error.
    var httpResponse: HTTPResponse { get set }

    /// The ID of the request that resulted in this error, if known.
    ///
    /// Defaults to the request ID in the headers of `httpResponse`.
    var requestID: String? { get }

    /// The second request ID, used by S3, of the request that resulted in this error, if known.
    ///
    /// Defaults to the value of the `x-amz-id-2` header of `httpResponse`.
    var requestID2: String? { get }
}

public extension HTTPError {

    /// The request ID in the headers of `httpResponse`: the value of the `x-amz-request-id` header, else of the
    /// `x-amzn-RequestId` header.
    var requestID: String? { httpResponse.requestID }

    /// The value of the `x-amz-id-2` header of `httpResponse`.
    var requestID2: String? { httpResponse.requestID2 }
}

/// An HTTP error that stores its request ID, so that the request ID can be set when the error is read from a response.
///
/// Code-generated modeled errors conform.  When a modeled error is read from an error response, its request ID is
/// set from the response body for protocols that put the request ID there, i.e. awsQuery, ec2Query & restXml,
/// else from the response headers.
public protocol RequestIDSettable: HTTPError {

    /// The ID of the request that resulted in this error, if known.
    var requestID: String? { get set }
}
