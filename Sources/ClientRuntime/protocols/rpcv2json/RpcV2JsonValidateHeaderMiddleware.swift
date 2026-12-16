//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import SmithyHTTPAPI

/// Rejects a response that does not have the `smithy-protocol: rpc-v2-json` header that every `rpcv2Json` response
/// must have.
public struct RpcV2JsonValidateHeaderMiddleware<Input, Output> {
    public init() {}
}

extension RpcV2JsonValidateHeaderMiddleware: Interceptor {

    public typealias InputType = Input
    public typealias OutputType = Output
    public typealias RequestType = HTTPRequest
    public typealias ResponseType = HTTPResponse

    public func readBeforeDeserialization(
        context: some BeforeDeserialization<InputType, RequestType, ResponseType>
    ) async throws {
        let response = context.getResponse()
        let smithyProtocolHeader = response.headers.value(for: "smithy-protocol")

        guard let smithyProtocolHeader else {
            throw ServiceResponseError.missingHeader(
                "smithy-protocol header is missing from a response over RpcV2 JSON!"
            )
        }

        guard smithyProtocolHeader == "rpc-v2-json" else {
            throw ServiceResponseError.badHeaderValue(
                "smithy-protocol header is set to \(smithyProtocolHeader) instead of expected value rpc-v2-json"
            )
        }
    }
}
