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
    /// Sight was running and had not begun to look: from its start to its first look, where something held that up.
    case notLooking
    /// The provider went on looking, but its watch on short-lived programs between two looks was at its limit, so a
    /// program that ran only then may have been missed, and its connections with it. It is a gap of the process stream
    /// alone: what the looks could see they saw, so no line ends at it, and none is parted by it (architecture §16.5).
    case watchLimited
    /// The provider went on looking, but its looks stopped at the most sockets one reads, so some programs went unread,
    /// and a connection of theirs that opened and closed meanwhile may have been missed. It is a gap of the process
    /// stream alone, as `watchLimited` is: a connection that a look could not see again says so itself (architecture
    /// §16.3).
    case lookLimited
}

public extension GapReason {
    /// Whether a resync follows this gap on the stream that reports it. Only a subscriber that fell behind is sent
    /// everything again; after any other gap the stream simply continues.
    var startsResync: Bool {
        self == .subscriberFellBehind
    }

    /// Whether something may have happened that Sight did not see while observing had stopped for this reason, so that
    /// a total over a time that holds the gap is a lower bound.
    ///
    /// Every reason there is today says only that Sight was not observing, or not all it follows, a Mac that slept
    /// through it included (architecture §6.2), so none tells of a time in which nothing could happen. A reason that
    /// does says `false` here.
    var mayHaveMissed: Bool {
        switch self {
        case .notRunning, .switchedOff, .fellBehind, .sourceFailed, .subscriberFellBehind, .notLooking,
             .watchLimited, .lookLimited: true
        }
    }

    /// Whether the provider went on looking all through it, and only one of its two limits held something back.
    var looksWentOn: Bool {
        switch self {
        case .watchLimited, .lookLimited: true
        case .notRunning, .switchedOff, .fellBehind, .sourceFailed, .subscriberFellBehind, .notLooking: false
        }
    }
}
