//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

@_spi(SchemaBasedSerde)
import struct Smithy.ShapeID

/// A protocol for types that are identified by a Shape ID.
///
/// Primary purpose is to facilitate sorting, filtering, etc.
protocol HasShapeID {
    var id: ShapeID { get }
}

extension Array where Element: HasShapeID {

    /// Sorts alphabetically by shape ID to match the ordering used by Kotlin-based codegen.
    ///
    /// Elements are ordered as they are by the comparator on `ShapeID`, but the string to be compared is
    /// created only once per element.  The comparator creates two of them for every comparison.
    /// - Returns: An array of elements in sorted order
    func smithySorted() -> Self {
        map { (sortKey: $0.id.absolute.lowercased(), element: $0) }
            .sorted { $0.sortKey < $1.sortKey }
            .map { $0.element }
    }
}

extension ShapeID: HasShapeID {

    /// ShapeID itself is made to conform to ``HasShapeID``.
    var id: ShapeID {
        self
    }
}
