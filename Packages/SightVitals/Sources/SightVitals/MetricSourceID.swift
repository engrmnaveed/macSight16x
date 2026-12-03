// SPDX-License-Identifier: Apache-2.0

/// Names a source of vitals, such as the CPU source or one sensor source.
///
/// An identifier is our own constant: it is made from a `StaticString` or a string literal, never from text read at
/// run time (docs/decisions.md #23 does the same for log text).
public struct MetricSourceID: Sendable, Hashable {
    /// The identifier as text, such as `cpu`.
    public let text: String

    /// Makes an identifier from one of our own constants.
    public init(_ name: StaticString) {
        text = name.description
    }

    /// Restores an identifier that was coded before. Not public, so it cannot be built from text by accident.
    init(decoded text: String) {
        self.text = text
    }
}

extension MetricSourceID: ExpressibleByStringLiteral {
    /// Makes an identifier from a string literal.
    public init(stringLiteral name: StaticString) {
        self.init(name)
    }
}

extension MetricSourceID: Codable {
    /// Decodes an identifier from its text.
    public init(from decoder: any Decoder) throws {
        try self.init(decoded: decoder.singleValueContainer().decode(String.self))
    }

    /// Encodes the identifier as its text alone.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}
