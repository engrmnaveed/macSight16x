// SPDX-License-Identifier: Apache-2.0

// One of the words both sides of the provider seam share (docs/engineering/architecture.md §16).
// It is in SightCore because SightNet and SightActors both use it and neither may import the other.

/// Why a record does not have a fact.
public enum UnknownReason: String, Sendable, Codable, Hashable, CaseIterable {
    /// The provider cannot know this kind of fact. Its coverage of it is `Coverage.unavailable`.
    case notCovered
    /// The provider knows this kind of fact but did not get it for this record.
    case notReported
}
