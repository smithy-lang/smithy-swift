//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import struct Foundation.Data
import enum Smithy.ByteStream
@_spi(SchemaBasedSerde)
import class Smithy.Schema
@_spi(SchemaBasedSerde)
import struct Smithy.ShapeID
import enum Smithy.ShapeType
import protocol Smithy.SmithyDocument
import struct Smithy.URIQueryItem
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.Codec
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.InterceptingSerializer
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.NoOpByDefaultShapeSerializer
@_spi(SchemaBasedSerde)
import class SmithySerialization.NoOpSerializer
@_spi(SchemaBasedSerde)
import struct SmithySerialization.Operation
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.SerializableStruct
@_spi(SchemaBasedSerde)
import struct SmithySerialization.SerializerError
@_spi(SchemaBasedSerde)
import protocol SmithySerialization.ShapeSerializer

@_spi(SchemaBasedSerde)
public final class HTTPBindingsSerializer: NoOpByDefaultShapeSerializer {
    let bindings: [HTTPBinding]

    /// This operation's bindings, resolved once for the operation and reused by every request.
    public let operationExtension: HTTPOperationExtension

    public var method: HTTPMethodType { operationExtension.method }

    private let mux: RequestBindingMultiplexer

    public init<Input, Output>(codec: any Codec, operation: Operation<Input, Output>) throws {
        // Everything derived from the model is resolved in this one extension, so this is the only
        // schema extension lookup a request performs.
        let operationExtension = try operation.schema.getOrCreateExtension(HTTPOperationExtension.self)
        self.operationExtension = operationExtension
        self.mux = try RequestBindingMultiplexer(codec: codec, operationExtension: operationExtension)

        // Keep a local copy of the bindings
        self.bindings = operationExtension.input.bindings
    }

    public func writeStruct<S: SerializableStruct>(_ schema: Schema, _ value: S) throws {
        // This will only ever be called on the input of an operation.
        // Use the multiplexer to serialize all members of this input struct,
        // selecting the right binding serializer for the job
        try value.serializeMembers(schema, self.mux)

        // Without this, a request missing a required query item could be sent as a different operation
        // that has the same method & path.
        try mux.querySerializer?.checkRequiredMembers()

        // If there was no payload, serialize the body-bound members
        if !operationExtension.input.hasPayloadBinding && operationExtension.input.hasBodyBinding {
            // Wrap the structure in a proxy and serialize it
            // The proxy writes members that are bound elsewhere to a no-op serializer
            let proxy = HTTPRequestBodyProxy(bindings: self.bindings, input: value)
            try mux.bodySerializer?.writeStruct(schema, proxy)
        }
    }

    /// The URI path, with each label replaced by its member's value.
    ///
    /// Throws if any label in the URI was not given a value.
    public var uri: String {
        get throws {
            try self.mux.labelSerializer.uri
        }
    }

    public var queryItems: [URIQueryItem] {

        // All explicit query items are preserved as-is, including repeats produced by list-valued
        // query members.
        let literalItems = self.mux.labelSerializer.uriQueryItems
        let boundItems = self.mux.querySerializer?.queryItems ?? []
        let queryItems = literalItems.isEmpty ? boundItems : literalItems + boundItems

        // The URI's literal query items and explicit `@httpQuery` bindings both take precedence over
        // `@httpQueryParams`; when a name is bound more than one way, the query-params entries for that
        // name are dropped.  Without any `@httpQueryParams` entries there is nothing to drop, and the
        // set of names bound elsewhere need not be built.
        guard let queryParamsItems = self.mux.queryParamsSerializer?.queryItems, !queryParamsItems.isEmpty else {
            return queryItems
        }
        let queryNames = Set(queryItems.map(\.name))

        // Return all sources of query items together
        return queryItems + queryParamsItems.filter { !queryNames.contains($0.name) }
    }

    /// The headers to be added to this HTTP request.
    ///
    /// Headers include those populated from `@httpHeader` and `@httpPrefixHeader` bindings, and a `Content-Type` header
    /// (if a mediaType is resolvable from either the payload or the body.)
    public var headers: Headers {
        // An explicit `@httpHeader` binding takes precedence over an `@httpPrefixHeaders` entry that
        // resolves to the same header name; that entry is dropped.  A collision is only possible when
        // the prefix is empty, since a non-empty prefix may not overlap with an `@httpHeader` binding.
        var headers = self.mux.headerSerializer?.headers ?? Headers()
        if let prefixHeaders = self.mux.prefixHeadersSerializer?.headers.headers {
            // Each header is appended only when no header has its name, so appending is the same as
            // adding, but leaves the name index unbuilt; nothing looks these headers up during
            // serialization.
            for prefixHeader in prefixHeaders where !headers.exists(name: prefixHeader.name) {
                headers.append(prefixHeader)
            }
        }
        if !headers.exists(name: "Content-Type"), let mediaType = mux.mediaType {
            headers.append(Header(name: "Content-Type", value: mediaType))
        }
        return headers
    }

    public var data: Data? {
        get throws {
            try self.mux.data
        }
    }

    public var body: ByteStream {
        get throws {
            guard let data = try self.mux.data else {
                return .noStream
            }
            return .data(data)
        }
    }

    public var mediaType: String? {
        self.mux.mediaType
    }
}

/// When passed into an input structure member, it selects the correct serializer to use based on the HTTP binding for that member.
///
/// A serializer for a binding that no member of the input uses is left `nil` rather than created, since
/// it would have nothing to serialize.  The label serializer is always present because the URI comes
/// from it even when the input binds no labels.
private struct RequestBindingMultiplexer: InterceptingSerializer {
    let bindings: [HTTPBinding]
    let headerSerializer: HTTPHeaderSerializer?
    let labelSerializer: HTTPLabelSerializer
    let prefixHeadersSerializer: HTTPPrefixHeadersSerializer?
    let querySerializer: HTTPQuerySerializer?
    let queryParamsSerializer: HTTPQueryParamsSerializer?
    let bodySerializer: (any ShapeSerializer)?
    let payloadSerializer: HTTPPayloadSerializer?
    let noOpSerializer: NoOpSerializer

    init(codec: any Codec, operationExtension: HTTPOperationExtension) throws {
        let bindingsExtension = operationExtension.input
        self.bindings = bindingsExtension.bindings
        self.headerSerializer = bindingsExtension.hasHeaderBinding ? HTTPHeaderSerializer() : nil
        self.labelSerializer = HTTPLabelSerializer(operationExtension: operationExtension)
        self.prefixHeadersSerializer =
            bindingsExtension.hasPrefixHeadersBinding ? HTTPPrefixHeadersSerializer() : nil
        self.querySerializer = bindingsExtension.hasQueryBinding
            ? HTTPQuerySerializer(requiredMembers: bindingsExtension.requiredQueryMembers) : nil
        self.queryParamsSerializer = bindingsExtension.hasQueryParamsBinding ? HTTPQueryParamsSerializer() : nil
        if bindingsExtension.payloadType != nil {
            self.bodySerializer = nil
            self.payloadSerializer = HTTPPayloadSerializer(codec: codec)
        } else {
            self.bodySerializer = try codec.makeSerializer()
            self.payloadSerializer = nil
        }
        self.noOpSerializer = NoOpSerializer()
    }

    // Select the serializer that matches this input member's binding.
    // Body is serialized separately, so no-op is used here.
    // A member's binding guarantees that its serializer was created, so the no-op fallbacks below are
    // unreachable; they stand in for the optionals rather than force-unwrapping them.
    func before(_ schema: Schema) throws -> any ShapeSerializer {
        return switch self.bindings[schema.index] {
        case .header:
            headerSerializer ?? noOpSerializer
        case .label:
            labelSerializer
        case .payload:
            payloadSerializer ?? noOpSerializer
        case .prefixHeaders:
            prefixHeadersSerializer ?? noOpSerializer
        case .query:
            querySerializer(for: schema) ?? noOpSerializer
        case .queryParams:
            queryParamsSerializer ?? noOpSerializer
        case .responseCode, .body: // responseCode should never appear in an input
            noOpSerializer
        }
    }

    // Let the query serializer know that this member has a value, since it checks for required ones.
    private func querySerializer(for member: Schema) -> HTTPQuerySerializer? {
        querySerializer?.willWrite(member: member)
        return querySerializer
    }

    // Return the payload if there is one, else the body.
    var data: Data? {
        get throws {
            try self.payloadSerializer?.data ?? self.bodySerializer?.data
        }
    }

    var mediaType: String? {
        (payloadSerializer ?? bodySerializer)?.mediaType
    }
}
