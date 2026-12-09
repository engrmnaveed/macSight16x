// SPDX-License-Identifier: Apache-2.0

import Foundation

// One of the words both sides of the provider seam share (docs/engineering/architecture.md §16).
// It is in SightCore because SightNet and SightActors both use it and neither may import the other.

/// A stretch of time in which a provider could not observe. Things may have been missed between the two times.
public struct ObservationGap: Sendable, Hashable {
    /// When the provider stopped observing.
    public let from: Date

    /// When it was observing again, or was expected to be when the gap was recorded. A provider that observes
    /// again sooner does not rewrite the gap: its first observation after `from` is where the gap ended.
    public let to: Date

    /// Why it could not observe.
    public let reason: GapReason

    /// Makes a gap between two times. The earlier one becomes `from`, whichever way they are given.
    public init(from: Date, to: Date, reason: GapReason) {
        self.from = min(from, to)
        self.to = max(from, to)
        self.reason = reason
    }
}

extension ObservationGap: Codable {
    private enum CodingKeys: String, CodingKey {
        case from
        case to
        case reason
    }

    /// Decodes a gap and puts its two times in order.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            from: container.decode(Date.self, forKey: .from),
            to: container.decode(Date.self, forKey: .to),
            reason: container.decode(GapReason.self, forKey: .reason)
        )
    }

    /// Encodes the two times and the reason.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(from, forKey: .from)
        try container.encode(to, forKey: .to)
        try container.encode(reason, forKey: .reason)
    }
}
