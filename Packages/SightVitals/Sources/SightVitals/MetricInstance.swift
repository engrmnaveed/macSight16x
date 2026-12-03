// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Which one of several things a metric is for: a core, a fan, an interface, a volume, a sensor.
public enum MetricInstance: Sendable, Hashable {
    /// A position the source counts itself, such as a core or a fan.
    case index(Int)
    /// A name the system reported, such as an interface, a volume or a sensor. Untrusted text.
    case named(ObservedString)
}

extension MetricInstance: Codable {
    private enum CodingKeys: String, CodingKey {
        case index
        case named
    }

    /// Decodes `{"index": 3}` or `{"named": {"text": …, "truncated": …}}`. Anything else is an error.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch (container.contains(.index), container.contains(.named)) {
        case (true, false):
            self = try .index(container.decode(Int.self, forKey: .index))
        case (false, true):
            self = try .named(container.decode(ObservedString.self, forKey: .named))
        default:
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: container.codingPath,
                    debugDescription: "An instance is coded under exactly one of the keys \"index\" and \"named\"."
                )
            )
        }
    }

    /// Encodes `{"index": 3}` or `{"named": {"text": …, "truncated": …}}`.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .index(index): try container.encode(index, forKey: .index)
        case let .named(name): try container.encode(name, forKey: .named)
        }
    }
}
