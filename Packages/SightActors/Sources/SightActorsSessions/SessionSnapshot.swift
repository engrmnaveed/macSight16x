// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Every session the seam holds now, as its readers were last told (`SessionSource.snapshot()`).
public struct SessionSnapshot: Sendable, Hashable {
    /// Every session the engine keeps: each going on, each ended one with a member still running, and the newest ended
    /// others. An outer session comes before every session inside it.
    public let sessions: [AgentSession]

    /// How many times what the snapshot holds has changed since the seam began: a reader that sees the same count
    /// twice has seen the same sessions.
    public let changeCount: Int

    /// The latest moment the seam reported, on the process stream's clock, or `nil` before the first. Idle is worked
    /// out from a "now" the reader chooses, never from this alone.
    public let latest: Date?

    /// What the engine and the seam let go of, and what broke their contracts.
    public let counts: SessionCounts

    /// Makes a snapshot.
    public init(sessions: [AgentSession], changeCount: Int, latest: Date?, counts: SessionCounts) {
        self.sessions = sessions
        self.changeCount = changeCount
        self.latest = latest
        self.counts = counts
    }

    /// A snapshot of nothing, before the seam has begun.
    public static let empty = SessionSnapshot(sessions: [], changeCount: 0, latest: nil, counts: SessionCounts())
}
