//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import ClientRuntime
import Smithy
import SmithyHTTPAPI
@_spi(SmithyReadWrite) import SmithyTestUtil
import Testing

@Suite
struct ProviderTests {

    func orchestratorBuilder() -> OrchestratorBuilder<MockInput, MockOutput, HTTPRequest, HTTPResponse> {
        return TestOrchestrator.httpBuilder()
            .serialize(MockSerializeMiddleware(id: "TestMiddleware", headerName: "TestName", headerValue: "TestValue"))
            .deserialize(MockDeserializeMiddleware<MockOutput>(id: "TestDeserializeMiddleware", responseClosure: MockOutput.responseClosure(_:)))
    }

    @Test
    func urlPathProvider() {
        var mockInput = MockInput()
        mockInput.value = 3

        #expect(MockInput.urlPathProvider(mockInput) == "/3")
    }

    @Test
    func urlPathMiddleware() async throws {
        var mockInput = MockInput()
        mockInput.value = 3

        let context = ContextBuilder().build()

        let builder = orchestratorBuilder()
        builder.attributes(context)
        builder.interceptors.add(URLPathMiddleware<MockInput, MockOutput>(MockInput.urlPathProvider(_:)))
        builder.deserialize(MockDeserializeMiddleware<MockOutput>(id: "TestDeserializeMiddleware", responseClosure: MockOutput.responseClosure(_:)))
        builder.executeRequest({ _, context in
            #expect(context.path == "/3")
            return HTTPResponse(body: ByteStream.noStream, statusCode: HTTPStatusCode.ok)
        })
        _ = try await builder.build().execute(input: mockInput)
    }

    @Test
    func queryItemMiddleware() async throws {
        var mockInput = MockInput()
        mockInput.value = 3

        let context = ContextBuilder().withPath(value: "/").build()

        let builder = orchestratorBuilder()
        builder.attributes(context)
        builder.serialize(QueryItemMiddleware<MockInput, MockOutput>(MockInput.queryItemProvider(_:)))
        builder.deserialize(MockDeserializeMiddleware<MockOutput>(id: "TestDeserializeMiddleware", responseClosure: MockOutput.responseClosure(_:)))
        builder.executeRequest({ request, context in
            #expect(request.queryItems?.count == 1)
            #expect(request.queryItems?.contains { $0.value == "3" } == true)
            return HTTPResponse(body: ByteStream.noStream, statusCode: HTTPStatusCode.ok)
        })
        _ = try await builder.build().execute(input: mockInput)
    }

    @Test
    func headerProvider() {
        var mockInput = MockInput()
        mockInput.value = 3

        #expect(MockInput.headerProvider(mockInput).headers.count == 1)
    }

    @Test
    func headerMiddleware() async throws {
        var mockInput = MockInput()
        mockInput.value = 3

        let context = ContextBuilder().withPath(value: "/").build()

        let builder = orchestratorBuilder()
        builder.attributes(context)
        builder.serialize(HeaderMiddleware<MockInput, MockOutput>(MockInput.headerProvider(_:)))
        builder.deserialize(MockDeserializeMiddleware<MockOutput>(id: "TestDeserializeMiddleware", responseClosure: MockOutput.responseClosure(_:)))
        builder.executeRequest({ (request, context) in
            #expect(request.headers.headers.contains { $0.value == ["3"] })
            return HTTPResponse(body: ByteStream.noStream, statusCode: HTTPStatusCode.ok)
        })
        _ = try await builder.build().execute(input: mockInput)
    }
}

extension MockInput {

    static func urlPathProvider(_ mock: MockInput) -> String? {
        guard let value = mock.value else {
            return nil
        }
        return "/\(value)"
    }

    static func queryItemProvider(_ mock: MockInput) -> [URIQueryItem] {
        var items = [URIQueryItem]()

        if let value = mock.value {
            let valueQueryItem = URIQueryItem(name: "test", value: "\(value)")
            items.append(valueQueryItem)
        }
        return items
    }

    static func headerProvider(_ mock: MockInput) -> Headers {
        var items = Headers()

        if let value = mock.value {
            let headerItem = Header(name: "test", value: "\(value)")
            items.add(headerItem)
        }

        return items
    }
}
