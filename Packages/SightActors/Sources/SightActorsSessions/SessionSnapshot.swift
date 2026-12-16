// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Every session the seam holds now, as its readers were last told (`SessionSource.snapshot()`).
public struct SessionSnapshot: Sendable, Hashable {
    /// Every session the engine keeps, as of the last moment observed: each going on, each ended one with a member
    /// still running, and the newest ended others. An outer session comes before every session inside it. While
    /// `notObservedSince` is set, none of them is known since that moment.
    public let sessions: [AgentSession]

    /// How many times what the snapshot holds has changed since the seam began: a reader that sees the same count
    /// twice has seen the same sessions.
    public let changeCount: Int

    /// The latest moment the seam reported, on the process stream's clock, or `nil` before the first. Idle is worked
    /// out from a "now" the reader chooses, never from this alone.
    public let latest: Date?

    /// The last moment observed, while observing has stopped: the provider's stream ended and observing has not been
    /// seen to resume. While it is set, show every session as not known since then, never as running now, idle or
    /// ended. `nil` while observing.
    public let notObservedSince: Date?

    /// What the engine and the seam let go of, and what broke their contracts.
    public let counts: SessionCounts

    /// Makes a snapshot.
    public init(
        sessions: [AgentSession],
        changeCount: Int,
        latest: Date?,
        notObservedSince: Date?,
        counts: SessionCounts
    ) {
        self.sessions = sessions
        self.changeCount = changeCount
        self.latest = latest
        self.notObservedSince = notObservedSince
        self.counts = counts
    }

    /// A snapshot of nothing, before the seam has begun.
    public static let empty = SessionSnapshot(
        sessions: [],
        changeCount: 0,
        latest: nil,
        notObservedSince: nil,
        counts: SessionCounts()
    )
}
