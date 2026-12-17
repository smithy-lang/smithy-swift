//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import protocol ClientRuntime.HTTPError
import protocol ClientRuntime.RequestIDSettable
import protocol ClientRuntime.ServiceError
import struct ClientRuntime.UnknownHTTPServiceError
import struct Foundation.Data
@_spi(SchemaBasedSerde)
import class Smithy.AWSQueryErrorTrait
import enum Smithy.ClientError
import class Smithy.Context
@_spi(SchemaBasedSerde)
import struct Smithy.ShapeID
@_spi(SchemaBasedSerde)
import class SmithyFormURL.Serializer
import class SmithyHTTPAPI.HTTPRequest
import class SmithyHTTPAPI.HTTPRequestBuilder
import class SmithyHTTPAPI.HTTPResponse
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.ClientProtocol
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.Codec
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.DeserializableStruct
@_spi(SchemaBasedSerde)
import struct SmithySerialization.Operation
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.SerializableStruct
@_spi(SchemaBasedSerde)
import class SmithyXML.Deserializer
@_spi(SchemaBasedSerde)
import struct SmithyXML.XMLCodec

/// The client side of the `awsQuery` protocol.
///
/// See https://smithy.io/2.0/aws/protocols/aws-query-protocol.html
@_spi(SchemaBasedSerde)
public struct HTTPClientProtocol: SmithySerialization.ClientProtocol {

    public typealias RequestType = HTTPRequest
    public typealias ResponseType = HTTPResponse

    /// The version of the service, which is sent with every request as the `Version` parameter.
    public let version: String

    public var id: ShapeID { .init("aws.protocols", "awsQuery") }

    /// `nil`, since awsQuery requests are form URL-encoded but responses are XML.
    ///
    /// The form URL-encoded request serializer is created directly, and responses are read with `XMLCodec`.
    public var codec: (any SmithySerialization.Codec)? { nil }

    /// Creates the awsQuery client protocol for a service.
    /// - Parameter version: The `version` of the service shape, i.e. `2010-05-08`.
    public init(version: String) {
        self.version = version
    }

    public func serializeRequest<Input, Output>(
        operation: Operation<Input, Output>,
        input: Input,
        requestBuilder: HTTPRequestBuilder,
        context: Context
    ) throws where Input: SerializableStruct, Output: DeserializableStruct {
        // The body is the input's members, preceded by the Action & Version parameters.
        let serializer = SmithyFormURL.Serializer(
            variant: .awsQuery,
            action: operation.schema.id.name,
            version: version
        )
        try input.serialize(serializer)
        requestBuilder.withBody(.data(try serializer.data))

        // awsQuery requests are always sent to the path `/`.
        requestBuilder.withPath("/")
        context.path = requestBuilder.path
    }

    public func deserializeResponse<Input, Output>(
        operation: Operation<Input, Output>,
        context: Context,
        response: HTTPResponse
    ) async throws -> Output where Input: SerializableStruct, Output: DeserializableStruct {
        let data = try await response.body.readData() ?? Data()

        if response.statusCode.isSuccess {
            // The output is wrapped in <OperationNameResponse><OperationNameResult>.  An output with no members
            // may have no result element at all, which deserializes as an empty output.
            let codec = XMLCodec(wrapperElementName: "\(operation.schema.id.name)Result")
            return try Output.deserialize(codec.makeDeserializer(data: data))
        }

        // The error is wrapped in <ErrorResponse><Error>.  Read its code & message first.
        // A body that is not valid XML, i.e. one produced by an intermediary, yields no fields
        // instead of an error, so that the HTTP response is still surfaced to the caller.
        let baseError = try? BaseError.deserialize(Self.errorCodec.makeDeserializer(data: data))

        // The request ID is in the error response body, else in the response headers.
        let requestID = Self.requestID(data: data) ?? response.requestID

        // If the error has no code, it can't be matched to a modeled error.
        guard let code = baseError?.code else {
            throw UnknownHTTPServiceError(
                httpResponse: response, message: baseError?.message, typeName: nil, requestID: requestID
            )
        }

        // Find the modeled error for the code.  The code is the one in the error's awsQueryError trait,
        // else the error's shape name.
        let registryEntry = operation.errorTypeRegistry.find { entry in
            (entry.schema.getTrait(AWSQueryErrorTrait.self)?.code ?? entry.schema.id.name) == code
        }
        guard let registryEntry else {
            throw UnknownHTTPServiceError(
                httpResponse: response, message: baseError?.message, typeName: code, requestID: requestID
            )
        }

        // Deserialize the modeled error from the Error element.  The XML is read again, since the
        // deserializer reads the XML as it is parsed, and the base error fields above were read already.
        let error = try registryEntry.swiftType.deserialize(Self.errorCodec.makeDeserializer(data: data))

        // Cast the error so that we can fill its fields
        guard var modeledError = error as? ServiceError & HTTPError & Error else {
            throw ClientError.invalidValue(
                "Modeled error does not conform to ServiceError & HTTPError & Error.  " +
                "This should never happen, please file a bug on aws-sdk-swift."
            )
        }

        // Fill in the message, if there was one.  A modeled `message` member is
        // deserialized into the error's `properties` and is left untouched here.
        if let message = baseError?.message {
            modeledError.message = message
        }
        modeledError.httpResponse = response

        // Set the request ID, if the error stores one.  Code-generated modeled errors do.
        if var requestIDSettable = modeledError as? any ServiceError & RequestIDSettable & Error {
            requestIDSettable.requestID = requestID
            modeledError = requestIDSettable
        }

        // Throw the error to the caller
        throw modeledError
    }

    /// The codec for an awsQuery error response, which reads the `Error` element.
    private static let errorCodec = XMLCodec(wrapperElementName: "Error")

    /// Returns the request ID in an awsQuery error response body, or `nil` if there is none.
    ///
    /// The `RequestId` element is a child of the `ErrorResponse` root element.
    ///
    /// See https://smithy.io/2.0/aws/protocols/aws-query-protocol.html#operation-error-serialization
    private static func requestID(data: Data) -> String? {
        guard let requestID = try? SmithyXML.Deserializer(data: data).childText(named: "RequestId"),
              !requestID.isEmpty else { return nil }
        return requestID
    }
}
