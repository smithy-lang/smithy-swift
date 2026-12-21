/*
 * Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
 * SPDX-License-Identifier: Apache-2.0.
 */

package software.amazon.smithy.swift.codegen

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import software.amazon.smithy.swift.codegen.integration.testFunctionName

class TestFunctionNameTests {
    @Test
    fun `it lowercases the first letter of the test ID`() {
        assertEquals("restJsonHttpPrefixHeadersPresent", testFunctionName("RestJsonHttpPrefixHeadersPresent"))
        assertEquals("s3PreservesLeadingDotSegmentInUriLabel", testFunctionName("S3PreservesLeadingDotSegmentInUriLabel"))
        assertEquals("already_lowercase", testFunctionName("already_lowercase"))
    }

    @Test
    fun `it escapes a test ID that becomes a Swift reserved word`() {
        assertEquals("`default`", testFunctionName("Default"))
    }
}
