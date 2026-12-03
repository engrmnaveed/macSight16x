// SPDX-License-Identifier: Apache-2.0

// One of the words both sides of the provider seam share (docs/engineering/architecture.md §16).
// It is in SightCore because SightNet and SightActors both use it and neither may import the other.

/// A fact a provider may or may not have. Not knowing is a case of its own, never a zero, an empty
/// string or a default.
public enum Observed<Value> {
    /// The provider has the fact.
    case known(Value)
    /// The provider does not have the fact, and why.
    case unknown(UnknownReason)
}

public extension Observed {
    /// Whether the provider has the fact.
    var isKnown: Bool {
        switch self {
        case .known: true
        case .unknown: false
        }
    }

    /// Why the fact is missing, or `nil` if it is not missing.
    var unknownReason: UnknownReason? {
        switch self {
        case .known: nil
        case let .unknown(reason): reason
        }
    }

    /// Changes a known value and leaves an unknown one unknown, with its reason.
    func map<Result>(_ transform: (Value) throws -> Result) rethrows -> Observed<Result> {
        switch self {
        case let .known(value): try .known(transform(value))
        case let .unknown(reason): .unknown(reason)
        }
    }
}

extension Observed: Sendable where Value: Sendable {}
extension Observed: Equatable where Value: Equatable {}
extension Observed: Hashable where Value: Hashable {}

private enum ObservedCodingKeys: String, CodingKey {
    case known
    case unknown
}

extension Observed: Codable where Value: Codable {
    /// Decodes `{"known": value}` or `{"unknown": reason}`. Anything else is an error: nothing decodes to a
    /// default.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: ObservedCodingKeys.self)
        switch (container.contains(.known), container.contains(.unknown)) {
        case (true, false):
            self = try .known(container.decode(Value.self, forKey: .known))
        case (false, true):
            self = try .unknown(container.decode(UnknownReason.self, forKey: .unknown))
        default:
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: container.codingPath,
                    debugDescription: "A fact is coded under exactly one of the keys \"known\" and \"unknown\"."
                )
            )
        }
    }

    /// Encodes `{"known": value}` or `{"unknown": reason}`.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: ObservedCodingKeys.self)
        switch self {
        case let .known(value): try container.encode(value, forKey: .known)
        case let .unknown(reason): try container.encode(reason, forKey: .unknown)
        }
    }
}
