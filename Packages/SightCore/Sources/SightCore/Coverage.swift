// SPDX-License-Identifier: Apache-2.0

// One of the words both sides of the provider seam share (docs/engineering/architecture.md §16).
// It is in SightCore because SightNet and SightActors both use it and neither may import the other.

/// How well a provider knows one kind of fact.
public enum Coverage: String, Sendable, Codable, Hashable, CaseIterable {
    /// The system reports it. One record can still lack it, and then says `UnknownReason.notReported`.
    case exact
    /// Seen only if it was there when the provider looked.
    case sampled
    /// Worked out from other facts. May be wrong.
    case inferred
    /// The provider cannot know it.
    case unavailable
}

public extension Coverage {
    /// Whether a record's fact agrees with this coverage of it: a value only where there is coverage, and
    /// `notCovered` as the reason only where there is none.
    func allows(_ fact: Observed<some Any>) -> Bool {
        switch (self, fact) {
        case (.unavailable, .unknown(.notCovered)): true
        case (.unavailable, _): false
        case (_, .unknown(.notCovered)): false
        default: true
        }
    }
}
