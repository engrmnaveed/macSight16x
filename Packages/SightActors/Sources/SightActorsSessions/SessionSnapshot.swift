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

    /// The latest moment the sessions were looked for at, on the same clock, whether or not one had changed: the last
    /// that the process stream told of. `nil` before its first opening was read, and until then no session in here
    /// means nothing. Never before `latest`, which stands still while no session changes.
    public let observedThrough: Date?

    /// The last moment observed, while observing has stopped: the provider's stream ended and observing has not been
    /// seen to resume. While it is set, show every session as not known since then, never as running now, idle or
    /// ended. `nil` while observing.
    public let notObservedSince: Date?

    /// Whether the first pass over the signatures is over (`ProcessEvent.firstPassEnded`) and the moment it ended at
    /// is settled, so that every agent it found is in here. An agent is known by its signature: until then one may run
    /// that nobody can know as one yet, and no session in here does not mean that none runs. It is `false` before the
    /// stream has said so, and again from the moment observing stops, or everything is forgotten, until the next
    /// stream says it.
    ///
    /// A process that starts later is asked who signed it in its turn, so an agent that just started can still be
    /// missing for some looks while this is `true`.
    ///
    /// It stays `true` when a new registry file or an answer of the person's changes what is known as an agent, though
    /// one known only by that change is in here no sooner than the moment under way is settled: at the latest once the
    /// stream has been quiet for `SessionServiceTiming.quietAfter`, a quarter of a second. Nothing in here tells of
    /// that wait. So a page that would say that no agent runs waits that long after such a change; an agent it finds
    /// comes as `SessionEvent.opened`.
    public let firstPassEnded: Bool

    /// What the engine and the seam let go of, and what broke their contracts.
    public let counts: SessionCounts

    /// Makes a snapshot.
    public init(
        sessions: [AgentSession],
        changeCount: Int,
        latest: Date?,
        observedThrough: Date?,
        notObservedSince: Date?,
        firstPassEnded: Bool = false,
        counts: SessionCounts
    ) {
        self.sessions = sessions
        self.changeCount = changeCount
        self.latest = latest
        self.observedThrough = observedThrough
        self.notObservedSince = notObservedSince
        self.firstPassEnded = firstPassEnded
        self.counts = counts
    }

    /// A snapshot of nothing, before the seam has begun.
    public static let empty = SessionSnapshot(
        sessions: [],
        changeCount: 0,
        latest: nil,
        observedThrough: nil,
        notObservedSince: nil,
        counts: SessionCounts()
    )
}
