//
// Copyright Amazon.com Inc. or its affiliates.
// All Rights Reserved.
//
// SPDX-License-Identifier: Apache-2.0
//

@_spi(SchemaBasedSerde)
public let allRuntimeTraitTypes: [any Trait.Type] = [
    // Traits defined in Smithy
    AWSQueryCompatibleTrait.self,
    AWSQueryErrorTrait.self,
    DefaultTrait.self,
    EC2QueryNameTrait.self,
    EventHeaderTrait.self,
    EventPayloadTrait.self,
    HTTPHeaderTrait.self,
    HTTPLabelTrait.self,
    HTTPPayloadTrait.self,
    HTTPPrefixHeadersTrait.self,
    HTTPQueryParamsTrait.self,
    HTTPQueryTrait.self,
    HTTPResponseCodeTrait.self,
    HTTPTrait.self,
    JSONNameTrait.self,
    MediaTypeTrait.self,
    RequiredTrait.self,
    S3UnwrappedXMLOutputTrait.self,
    SensitiveTrait.self,
    SparseTrait.self,
    StreamingTrait.self,
    TimestampFormatTrait.self,
    XMLAttributeTrait.self,
    XMLFlattenedTrait.self,
    XMLNamespaceTrait.self,
    XMLNameTrait.self,

    // Synthetic traits
    OriginalShapeIDTrait.self,
    TargetsUnitTrait.self,
]
