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
    /// The provider kept observing, but one subscriber fell more than `ProviderStream.bufferLimit` events behind
    /// and lost what it had not read. A resync follows on that subscriber's stream (architecture §16.2).
    case subscriberFellBehind
}

public extension GapReason {
    /// Whether a resync follows this gap on the stream that reports it. Only a subscriber that fell behind is sent
    /// everything again; after any other gap the stream simply continues.
    var startsResync: Bool {
        self == .subscriberFellBehind
    }
}
