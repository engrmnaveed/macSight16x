// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// One run of an agent, as the session engine keeps it (actors-and-agents §4).
///
/// Its identity is its root alone (decision #39 a); everything else is a fact about it. It holds a project's path and
/// a host's process, so it is never encoded or logged: printing it gives no path or name. Times are on the stream's
/// clock, except `rootStarted`, which is the kernel's wall clock and for display only.
public struct AgentSession: Sendable, Hashable {
    /// How a session ended: the window from the last sighting of the process whose exit ended it to the moment it was
    /// found gone. If the engine saw no process leave it, the window is all it knows: from the session's first sighting
    /// to the moment it was found ended, never exact.
    ///
    /// Once a gap counts against the session, which process ended it is not known for sure. Its end is then exact only
    /// if it was its root's own exit, after the gap; any other is a window from the last moment the session is known to
    /// have gone on.
    public struct End: Sendable, Hashable {
        /// When that process was last seen running, or, after a gap, the last moment the session is known to have gone
        /// on, if that is earlier.
        public let lastSeen: Date

        /// When it was found gone: the moment the session ended if `isExact`, else some time after.
        public let foundGone: Date

        /// Whether `foundGone` is the moment the session ended.
        public let isExact: Bool

        /// Whether the window reaches over a gap in observation: the end may have come while nothing was observed, as
        /// for a root a resync left out, which ended at some time inside the gap before it.
        public internal(set) var isInsideGap = false

        /// The window from `lastSeen` to `foundGone`, inside `gap` if it is not exact and overlaps it.
        static func window(lastSeen: Date, foundGone: Date, isExact: Bool, gap: ObservationGap?) -> Self {
            let overlaps = gap.map { lastSeen < $0.to && $0.from < foundGone } ?? false
            return End(lastSeen: lastSeen, foundGone: foundGone, isExact: isExact, isInsideGap: !isExact && overlaps)
        }
    }

    /// The gaps in observation that the session may have been going on during: each that came while it went on, and
    /// the latest one before it was found, if it may have begun unseen by that one's end. Of several gaps before it was
    /// found only the latest counts.
    public struct Gaps: Sendable, Hashable {
        /// How many.
        public internal(set) var count = 0

        /// The latest of them.
        public internal(set) var latest: ObservationGap?

        /// Counts one more.
        mutating func count(_ gap: ObservationGap) {
            count += 1
            latest = gap
        }
    }

    /// How many processes are in the session besides its root.
    public struct Counts: Sendable, Hashable {
        /// Members running now.
        public internal(set) var membersRunning = 0

        /// Of those, members that run the session's agent. After the end it is zero, since an ended session takes no
        /// new agent process (each starts a session of its own inside it), unless the engine's memory could not tell
        /// that the session had ended; a process counted then never makes the session go on again.
        public internal(set) var agentMembersRunning = 0

        /// How many times a process joined it. One no longer counts once a program read late shows that it was in
        /// another session all along.
        ///
        /// **Known issue:** one that is itself the agent of a session inside this one still counts, if it was told in
        /// this one before it was known as an agent (`AgentSession.replaced`). So this can be too high by the sessions
        /// begun right inside it.
        public internal(set) var joined = 0
    }

    /// The session: its root process, its agent and the kind of rule that recognized it.
    public let root: SessionRoot

    /// What the registry or the person said about the agent, or `nil` if neither said anything.
    public let agent: SessionAgentFacts?

    /// The registry file in use when it was recognized. Of an agent only the person told Sight about, that file says
    /// nothing.
    public let registry: RegistryIdentity

    /// The program it was recognized by, as its root process ran it then. Never log or encode it.
    public internal(set) var rootProgram: SessionRootProgram

    /// The sessions it was started inside, as its answers gave them. Once any answer naming it said the chain may be
    /// incomplete, or gave another chain, it says it may be incomplete for the rest of the session's life.
    public internal(set) var chain: SessionChain

    /// The session its root process was in before it ran this agent in its place, if the engine saw it in one.
    ///
    /// **Known issue:** it also names the session around one whose agent was known as such only after its process was
    /// told in that session, though the process ran nothing else before: when its signature was read later, as those of
    /// nearly all agents inside another's are when Sight starts beside them, or a new registry file or the person's
    /// answer knows it. So nobody may be told from this that one agent took another's place. `bounds` is right all the
    /// same (actors-and-agents §4, "Members").
    public let replaced: SessionRoot?

    /// The session its root process is in now, while that is another agent's: it ran that agent in its place.
    public internal(set) var rootNowIn: SessionRoot?

    /// The user ID its root process runs as, by the root's own records while it is in this session: it follows a root
    /// that changes its account, and once known it is never unknown again. What its other processes run as is not said
    /// here. Whose account that is, `accountKind(personUserID:)` tells.
    public internal(set) var owner: Observed<UInt32> = .unknown(.notReported)

    /// How much the root's own latest answer rests on.
    public internal(set) var strength: AttributionStrength

    /// When the engine first found it: the root's last sighting in the record it was found from.
    public let firstSeen: Date

    /// Whether `firstSeen` is when it began: the provider sees every start exactly, and the engine saw this one live.
    /// Not so when its root's signature was read only after it began.
    public let firstSeenIsStart: Bool

    /// What it was started from, as its root's first sight showed. Never log or encode it.
    public let host: HostApp

    /// Whether the host's process has exited, by the engine's own table: nobody may say then that the session runs
    /// inside it. Once so it stays so. `false` too where no process hosts it (`HostApp.process`).
    public internal(set) var hostHasExited = false

    /// Its project: the root's first known working directory.
    public internal(set) var project: SessionProject

    /// Its project's identifier, once it has a project the ledger could name.
    public internal(set) var projectID: ProjectID?

    /// Whether it is going on.
    public internal(set) var life: SessionLife

    /// How it ended, once it has.
    public internal(set) var end: End?

    /// The latest activity of each kind noted in it.
    public internal(set) var activity: SessionActivity

    /// Its members.
    public internal(set) var counts: Counts

    /// The gaps in observation it may have been going on during. Idle is never counted from before the latest's end.
    public internal(set) var gaps = Gaps()

    /// The last moment it is known to have gone on, whatever a gap hid: as a gap began, if its root ran then or if it
    /// was the first to count against it, and as its root left. `nil` before either.
    var knownOnUntil: Date?

    /// When its root process started, from its key: the kernel's wall clock, for display only.
    public var rootStarted: Date {
        root.process.startDate
    }

    /// Every session that bounds it: the sessions it was started inside, and the one its root left for it.
    public var bounds: [SessionRoot] {
        guard let replaced, !chain.sessions.contains(replaced) else { return chain.sessions }
        return chain.sessions + [replaced]
    }

    /// Whether `bounds` is known to be whole: the chain is complete, left nothing out, and holds the session the root
    /// left. When it is not, the stricter reading applies.
    public var boundsAreKnown: Bool {
        chain.isComplete && chain.leftOut == 0 && bounds.count == chain.sessions.count
    }

    /// The evidence that it runs unattended, for a time `now` on the stream's clock, or `nil` when nothing says where
    /// its agent is used: the registry does not list it, or said nothing about it.
    public func unattended(at now: Date) -> UnattendedEvidence? {
        agent?.surface.map {
            UnattendedEvidence(host: host, surface: $0, observedFor: now.timeIntervalSince(firstSeen))
        }
    }
}

extension AgentSession {
    /// Notes that it is known to have gone on at a moment.
    mutating func noteKnownOn(at time: Date) {
        knownOnUntil = max(knownOnUntil ?? firstSeen, time)
    }

    /// Notes that its root left: it is known to have gone on until then, or until its root was last seen where the exit
    /// is not exact. That it went on as a gap began before rested on its root too, so an earlier last sighting takes it
    /// back. A root that a resync left out has no last sighting but the one it had before, which takes nothing back.
    mutating func noteRootLeft(_ exit: ProcessExit, lastSeen: Date, isLeftOut: Bool) {
        if isLeftOut {
            noteKnownOn(at: lastSeen)
        } else {
            knownOnUntil = exit.isExact ? exit.time : lastSeen
        }
    }

    /// Its end, given how the last process seen to hold it open left it.
    ///
    /// With no gap counted against it, that is its end. A gap can have hidden a process that held it open and stopped,
    /// and one that seems to have held it since may have begun a session of its own there. So after a gap it ended at
    /// some time between the last moment it is known to have gone on and that leaving, or the gap's end if the process
    /// left before that. Where the two are one moment, that is the exact end: its root's own exit, no earlier than the
    /// gap's end.
    func end(leftIn window: End) -> End {
        guard let gap = gaps.latest else { return window }
        let known = knownOnUntil ?? firstSeen
        if window.isExact, window.foundGone == known, known >= gap.to {
            return window
        }
        var end = End.window(
            lastSeen: min(window.lastSeen, known), foundGone: max(window.foundGone, gap.to), isExact: false, gap: gap
        )
        end.isInsideGap = end.isInsideGap || window.isInsideGap
        return end
    }

    /// Takes in the chain of another answer that names this session. A chain that says it may be incomplete, or that
    /// differs, makes this one say it may be incomplete; nothing makes it complete again.
    mutating func take(_ other: SessionChain?) {
        guard let other else {
            chain.isComplete = false
            return
        }
        if other.sessions != chain.sessions || other.leftOut != chain.leftOut || !other.isComplete {
            chain.isComplete = false
        }
        chain.leftOut = max(chain.leftOut, other.leftOut)
    }
}
