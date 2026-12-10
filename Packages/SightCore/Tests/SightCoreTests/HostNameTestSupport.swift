// SPDX-License-Identifier: Apache-2.0

@testable import SightCore
import Testing

/// One case of a table test: what it is, its input, and what it must give. Its name is what the test report shows.
struct DomainCase<Input: Sendable, Expected: Sendable>: Sendable, CustomTestStringConvertible {
    let name: String
    let input: Input
    let expected: Expected

    init(_ name: String, _ input: Input, _ expected: Expected) {
        self.name = name
        self.input = input
        self.expected = expected
    }

    var testDescription: String {
        name
    }
}

/// A host from observed text that must be a host name.
func host(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> HostName {
    try #require(HostName(ObservedString(text)), "not a host name", sourceLocation: sourceLocation)
}
