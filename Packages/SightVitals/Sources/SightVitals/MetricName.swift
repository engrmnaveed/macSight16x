// SPDX-License-Identifier: Apache-2.0

/// Names what a metric measures, such as CPU usage or one fan's speed.
///
/// A name is our own constant: it is made from a `StaticString` or a string literal, never from text read at run
/// time (docs/decisions.md #23 does the same for log text). Which interface, volume or sensor a reading is for goes
/// in the metric's `MetricInstance`. The source that defines a name documents its unit, and for a state, what each
/// number means.
public struct MetricName: Sendable, Hashable {
    /// The name as text, such as `cpu.usage`.
    public let text: String

    /// Makes a name from one of our own constants.
    public init(_ name: StaticString) {
        text = name.description
    }

    /// Restores a name that was coded before. Not public, so a source cannot build a name from text by accident.
    init(decoded text: String) {
        self.text = text
    }
}

extension MetricName: ExpressibleByStringLiteral {
    /// Makes a name from a string literal.
    public init(stringLiteral name: StaticString) {
        self.init(name)
    }
}

extension MetricName: Codable {
    /// Decodes a name from its text.
    public init(from decoder: any Decoder) throws {
        try self.init(decoded: decoder.singleValueContainer().decode(String.self))
    }

    /// Encodes the name as its text alone.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}
