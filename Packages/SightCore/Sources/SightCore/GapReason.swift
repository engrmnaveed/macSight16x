// SPDX-License-Identifier: Apache-2.0

// One of the words both sides of the provider seam share (docs/engineering/architecture.md §16).
// It is in SightCore because SightNet and SightActors both use it and neither may import the other.

/// Why a provider could not observe for a while.
public enum GapReason: String, Sendable, Codable, Hashable, CaseIterable {
    /// The provider was not running.
    case notRunning
    /// The person turned it off.
    case switchedOff
    /// It could not keep up and dropped records.
    case fellBehind
    /// What it reads from stopped answering.
    case sourceFailed
}
