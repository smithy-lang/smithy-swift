//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

import Foundation
import JSONDeserializerChecks
import XCTest

/// Runs the checks on every file in the corpus, including those saved for inputs that once failed.
final class CorpusTests: XCTestCase {

    func test_corpus_passesAllChecks() throws {
        let corpus = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // JSONDeserializerFuzzTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // fuzz
            .appendingPathComponent("corpus/json-deserializer")
        let files = try FileManager.default.contentsOfDirectory(at: corpus, includingPropertiesForKeys: nil)
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let data = try Data(contentsOf: file)
            XCTAssertNoThrow(try JSONDeserializerChecks.run(data), file.lastPathComponent)
        }
    }
}
