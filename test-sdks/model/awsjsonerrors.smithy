$version: "2.0"

namespace smithy.swift.tests.AWSJSONErrors

use aws.protocols#awsJson1_0

/// A service for testing how the awsJson client protocol fills in the errors it throws.
@awsJson1_0
service AWSJSONErrors {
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
