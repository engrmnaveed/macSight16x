// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The sessions a session was started inside, outermost first, as far as they are known.
public struct SessionChain: Sendable, Codable, Hashable {
    /// The most enclosing sessions a chain lists. Past it, the outermost is kept with the nearest ones.
    public static let limit = 4

    /// A session started inside no other, as far as the whole walk up to `launchd` shows.
    public static let none = SessionChain(sessions: [], leftOut: 0, isComplete: true)

    /// A session whose enclosing sessions are not known.
    public static let notKnown = SessionChain(sessions: [], leftOut: 0, isComplete: false)

    /// The enclosing sessions, the outermost first and the one it was started in last. Never the session itself.
    /// The sessions its root process was in before it replaced its program with this agent's are listed too: a
    /// process never leaves a session by replacing its program.
    public var sessions: [SessionRoot]

    /// How many sessions between the outermost and the nearest were left out to stay within `limit`.
    public var leftOut: Int

    /// Whether nothing lies outside the outermost listed session. False when the sessions further out are not
    /// known: the walk stopped before `launchd`, or what was remembered of them was dropped. Also false when a
    /// root came back to an agent it ran before and the chain that session was first given cannot be named
    /// whole again.
    public var isComplete: Bool

    /// Makes a chain.
    public init(sessions: [SessionRoot], leftOut: Int, isComplete: Bool) {
        self.sessions = sessions
        self.leftOut = leftOut
        self.isComplete = isComplete
    }

    /// Whether it lists at least one enclosing session.
    public var isNested: Bool {
        !sessions.isEmpty
    }
}

extension SessionChain {
    /// The chain of `root`, a session started inside `outer`, whose own chain is `outerChain`.
    ///
    /// When the root process was in `outer` and replaced its program with another agent's, `outer` is the session
    /// it replaced, and it stays in the chain: a process never leaves a session by replacing its program. A
    /// session is never inside itself. If `root` is already in the chain, its process has come back to an agent
    /// it ran before: it is that session again, and keeps only what lies outside it there. Everything after it
    /// in the chain is a session the same process ran later, since a session's chain lists only sessions whose
    /// roots started no later than its own. When sessions were left out between the outermost and `root`, some
    /// may have been in the chain `root` was first given and cannot be named again, so the chain says it may be
    /// incomplete.
    static func startedInside(
        _ outer: SessionRoot,
        chain outerChain: SessionChain,
        root: SessionRoot
    ) -> SessionChain {
        var sessions = outerChain.sessions
        sessions.append(outer)
        if let again = sessions.firstIndex(of: root) {
            sessions.removeSubrange(again...)
            guard again > 0 else {
                // The sessions left out lie just inside the outermost, so they go with it when it is the one cut.
                return SessionChain(sessions: sessions, leftOut: 0, isComplete: outerChain.isComplete)
            }
            let leftOut = outerChain.leftOut
            return SessionChain(sessions: sessions, leftOut: leftOut, isComplete: outerChain.isComplete && leftOut == 0)
        }
        var leftOut = outerChain.leftOut
        let excess = sessions.count - limit
        if excess > 0 {
            // Keep the outermost, which the person started, and the nearest ones.
            sessions.removeSubrange(1 ..< 1 + excess)
            leftOut += excess
        }
        return SessionChain(sessions: sessions, leftOut: leftOut, isComplete: outerChain.isComplete)
    }
}
