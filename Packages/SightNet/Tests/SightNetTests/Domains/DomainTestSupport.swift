// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightNet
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

/// ASCII bytes as text: each byte is one scalar.
func asciiText(_ bytes: some Sequence<UInt8>) -> String {
    String(String.UnicodeScalarView(bytes.map { Unicode.Scalar($0) }))
}

/// A host from text that must be a host name.
func host(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> HostName {
    try #require(HostName(ObservedString(text)), "not a host name", sourceLocation: sourceLocation)
}

/// A small seeded random number generator (SplitMix64), so that a failing case can be made again from its seed.
struct SuffixRandom: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    /// A number below `bound`.
    mutating func below(_ bound: Int) -> Int {
        Int(next() % UInt64(bound))
    }

    /// True `percent` times in a hundred.
    mutating func chance(_ percent: Int) -> Bool {
        below(100) < percent
    }

    /// One of the elements, which must not be empty.
    mutating func pick<Element>(_ elements: [Element]) -> Element {
        elements[below(elements.count)]
    }
}
