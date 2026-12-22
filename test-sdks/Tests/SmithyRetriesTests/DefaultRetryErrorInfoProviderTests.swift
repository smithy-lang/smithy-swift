//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import SmithyHTTPAPI
import Foundation
import XCTest
@testable import ClientRuntime

final class DefaultRetryErrorInfoProviderTests: XCTestCase {

    // MARK: - HTTPError

    func test_returnsErrorInfoWhenErrorIsARetryableHTTPStatusCode() {

        struct RetryableHTTPError: Error, HTTPError {
            var httpResponse: HTTPResponse

            init(statusCode: HTTPStatusCode) {
                self.httpResponse = HTTPResponse(headers: Headers(), statusCode: statusCode)
            }
        }

        XCTAssertEqual(
            DefaultRetryErrorInfoProvider.errorInfo(for: RetryableHTTPError(statusCode: .internalServerError)),
            .init(errorType: .serverError, retryAfterHint: nil, isTimeout: false)
        )
        XCTAssertEqual(
            DefaultRetryErrorInfoProvider.errorInfo(for: RetryableHTTPError(statusCode: .badGateway)),
            .init(errorType: .serverError, retryAfterHint: nil, isTimeout: false)
        )
        XCTAssertEqual(
            DefaultRetryErrorInfoProvider.errorInfo(for: RetryableHTTPError(statusCode: .serviceUnavailable)),
            .init(errorType: .serverError, retryAfterHint: nil, isTimeout: false)
        )
        XCTAssertEqual(
            DefaultRetryErrorInfoProvider.errorInfo(for: RetryableHTTPError(statusCode: .gatewayTimeout)),
            .init(errorType: .serverError, retryAfterHint: nil, isTimeout: false)
        )
    }

    func test_returnsThrottlingWhenErrorIsABare429() {

        struct TooManyRequestsHTTPError: Error, HTTPError {
            var httpResponse = HTTPResponse(headers: Headers(), statusCode: .tooManyRequests)
        }

        XCTAssertEqual(
            DefaultRetryErrorInfoProvider.errorInfo(for: TooManyRequestsHTTPError()),
            .init(errorType: .throttling, retryAfterHint: nil, isTimeout: false)
        )
    }

    func test_returnsNilWhenErrorIsANonRetryableModeledErrorWith429() {

        struct ModeledNonRetryable429Error: Error, ModeledError, HTTPError {
            static var typeName: String { "ModeledNonRetryable429Error" }
            static var fault: ClientRuntime.ErrorFault { .client }
            static var isRetryable: Bool { false }
            static var isThrottling: Bool { false }
            var requestID: String?
            var httpResponse = HTTPResponse(headers: Headers(), statusCode: .tooManyRequests)
        }

        XCTAssertNil(DefaultRetryErrorInfoProvider.errorInfo(for: ModeledNonRetryable429Error()))
    }

    // MARK: - Modeled errors

    func test_returnsErrorInfoWhenErrorIsModeledRetryableAndFaultIsServer() {

        struct ModeledRetryableServerError: Error, ModeledError {
            static var typeName: String { "ModeledRetryableServerError" }
            static var fault: ClientRuntime.ErrorFault { .server }
            static var isRetryable: Bool { true }
            static var isThrottling: Bool { false }
            var requestID: String?
        }

        let errorInfo = DefaultRetryErrorInfoProvider.errorInfo(for: ModeledRetryableServerError())
        XCTAssertEqual(errorInfo, .init(errorType: .serverError, retryAfterHint: nil, isTimeout: false))
    }

    func test_returnsErrorInfoWhenErrorIsModeledRetryableAndFaultIsClient() {

        struct ModeledRetryableClientError: Error, ModeledError {
            static var typeName: String { "ModeledRetryableClientError" }
            static var fault: ClientRuntime.ErrorFault { .client }
            static var isRetryable: Bool { true }
            static var isThrottling: Bool { false }
            var requestID: String?
        }

        let errorInfo = DefaultRetryErrorInfoProvider.errorInfo(for: ModeledRetryableClientError())
        XCTAssertEqual(errorInfo, .init(errorType: .clientError, retryAfterHint: nil, isTimeout: false))
    }

    func test_returnsErrorInfoWhenErrorIsModeledRetryableThrottlingAndFaultIsServer() {

        struct ModeledThrottlingServerError: Error, ModeledError {
            static var typeName: String { "ModeledThrottlingServerError" }
            static var fault: ClientRuntime.ErrorFault { .server }
            static var isRetryable: Bool { true }
            static var isThrottling: Bool { true }
            var requestID: String?
        }

        let errorInfo = DefaultRetryErrorInfoProvider.errorInfo(for: ModeledThrottlingServerError())
        XCTAssertEqual(errorInfo, .init(errorType: .throttling, retryAfterHint: nil, isTimeout: false))
    }

    func test_returnsErrorInfoWhenErrorIsModeledRetryableThrottlingAndFaultIsClient() {

        struct ModeledThrottlingClientError: Error, ModeledError {
            static var typeName: String { "ModeledThrottlingClientError" }
            static var fault: ClientRuntime.ErrorFault { .server }
            static var isRetryable: Bool { true }
            static var isThrottling: Bool { true }
            var requestID: String?
        }

        let errorInfo = DefaultRetryErrorInfoProvider.errorInfo(for: ModeledThrottlingClientError())
        XCTAssertEqual(errorInfo, .init(errorType: .throttling, retryAfterHint: nil, isTimeout: false))
    }

    func test_returnsNilWhenErrorIsServerAndNotRetryableNotThrottling() {

        struct ModeledServerError: Error, ModeledError {
            static var typeName: String { "ModeledServerError" }
            static var fault: ClientRuntime.ErrorFault { .server }
            static var isRetryable: Bool { false }
            static var isThrottling: Bool { false }
            var requestID: String?
        }

        let errorInfo = DefaultRetryErrorInfoProvider.errorInfo(for: ModeledServerError())
        XCTAssertEqual(errorInfo, nil)
    }

    func test_returnsNilWhenErrorIsClientAndNotRetryableNotThrottling() {

        struct ModeledClientError: Error, ModeledError {
            static var typeName: String { "ModeledClientError" }
            static var fault: ClientRuntime.ErrorFault { .client }
            static var isRetryable: Bool { false }
            static var isThrottling: Bool { false }
            var requestID: String?
        }

        let errorInfo = DefaultRetryErrorInfoProvider.errorInfo(for: ModeledClientError())
        XCTAssertEqual(errorInfo, nil)
    }

    // MARK: - NSURLErrorDomain

    func test_errorInfo_returnsRetryAfterNetworkConnectionLostError() {
        let connectionWasLost = NSError(domain: NSURLErrorDomain, code: -1005)
        let errorInfo = DefaultRetryErrorInfoProvider.errorInfo(for: connectionWasLost)
        XCTAssertEqual(errorInfo, .init(errorType: .transient, retryAfterHint: nil, isTimeout: false))
    }

    func test_errorInfo_returnsRetryAfterNetworkTimeout() {
        let timedOut = NSError(domain: NSURLErrorDomain, code: -1001)
        let errorInfo = DefaultRetryErrorInfoProvider.errorInfo(for: timedOut)
        XCTAssertEqual(errorInfo, .init(errorType: .transient, retryAfterHint: nil, isTimeout: true))
    }

    func test_errorInfo_returnsRetryAfterCannotFindHost() {
        let cannotFindHost = NSError(domain: NSURLErrorDomain, code: -1003)
        let errorInfo = DefaultRetryErrorInfoProvider.errorInfo(for: cannotFindHost)
        XCTAssertEqual(errorInfo, .init(errorType: .transient, retryAfterHint: nil, isTimeout: false))
    }

    func test_errorInfo_returnsRetryAfterCannotConnectToHost() {
        let cannotConnectToHost = NSError(domain: NSURLErrorDomain, code: -1004)
        let errorInfo = DefaultRetryErrorInfoProvider.errorInfo(for: cannotConnectToHost)
        XCTAssertEqual(errorInfo, .init(errorType: .transient, retryAfterHint: nil, isTimeout: false))
    }

    func test_errorInfo_returnsNilForNonRetryableURLError() {
        let badURL = NSError(domain: NSURLErrorDomain, code: -1000)
        XCTAssertNil(DefaultRetryErrorInfoProvider.errorInfo(for: badURL))
    }
}
