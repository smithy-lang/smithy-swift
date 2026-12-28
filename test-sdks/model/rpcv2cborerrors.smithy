$version: "2.0"

namespace smithy.swift.tests.RPCv2CBORErrors

use smithy.protocols#rpcv2Cbor

/// A service for testing how the rpcv2Cbor client protocol fills in the errors it throws.
@rpcv2Cbor
service RPCv2CBORErrors {
    version: "2026-12-22"
    operations: [
        GreetingWithErrors
    ]
}

operation GreetingWithErrors {
    input := {}
    output := {
        greeting: String
    }
    errors: [
        InvalidGreeting
    ]
}

@error("client")
structure InvalidGreeting {
    Message: String
}
