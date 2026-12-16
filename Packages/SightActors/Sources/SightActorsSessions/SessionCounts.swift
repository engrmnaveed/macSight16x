// SPDX-License-Identifier: Apache-2.0

/// What the session engine and its seam let go of to stay within their bounds, and how often a contract was broken.
/// Each is a running total since the seam began.
public struct SessionCounts: Sendable, Hashable {
    /// Ended sessions the engine dropped to stay within its limit. The store keeps the history.
    public internal(set) var endedSessionsDropped = 0

    /// Processes the attribution memory let go of to stay within its capacity. A chain that needed one says it may be
    /// incomplete.
    public internal(set) var memoryEvictions = 0

    /// Exited records the process table let go of at its limit.
    public internal(set) var exitsDroppedAtLimit = 0

    /// Events that came at a moment already settled: each is a settle made while an event of that moment could still
    /// come, as when the stream seemed quiet and was not.
    public internal(set) var eventsAfterSettle = 0

    /// Times the provider's stream ended and the seam subscribed again.
    public internal(set) var resubscriptions = 0

    /// Times the engine let go of a session going on before the seam could report its end, so every reader was given
    /// a resync that shows it ended inside a gap.
    public internal(set) var endsNotReported = 0

    /// Times a reader fell behind and was given a resync.
    public internal(set) var readersFellBehind = 0

    /// None yet.
    public init() {}
}
