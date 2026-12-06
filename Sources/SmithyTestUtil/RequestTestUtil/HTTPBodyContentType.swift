//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

/// The format in which a protocol test compares HTTP bodies.
public enum HTTPBodyContentType {
    case xml
    case json
    case formURL
    case cbor
}

extension HTTPBodyContentType {

    /// Determines the body format from a media type, e.g. `application/json`.
    ///
    /// Returns `nil` for media types that are compared byte-for-byte, or if the media type is `nil`.
    public init?(mediaType: String?) {
        // Match anywhere in the media type, so that e.g. `application/x-amz-json-1.0` is JSON.
        let mediaType = mediaType?.lowercased() ?? ""
        if mediaType.contains("x-www-form-urlencoded") {
            self = .formURL
        } else if mediaType.contains("json") {
            self = .json
        } else if mediaType.contains("cbor") {
            self = .cbor
        } else if mediaType.contains("xml") {
            self = .xml
        } else {
            return nil
        }
    }
}
