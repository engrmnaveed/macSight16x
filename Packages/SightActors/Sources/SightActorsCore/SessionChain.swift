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

    /// The enclosing sessions, the outermost first and the one it was started in last. Never the session's
    /// own root process.
    public var sessions: [SessionRoot]

    /// How many sessions between the outermost and the nearest were left out to stay within `limit`.
    public var leftOut: Int

    /// Whether nothing lies outside the outermost listed session. False when the sessions further out are not
    /// known: the walk stopped before `launchd`, or what was remembered of them was dropped.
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
    /// The chain of a session that `process` started inside `outer`, whose own chain is `outerChain`.
    static func startedInside(
        _ outer: SessionRoot,
        chain outerChain: SessionChain,
        by process: ProcessKey
    ) -> SessionChain {
        var sessions = outerChain.sessions
        sessions.append(outer)
        // A process that replaces one agent with another stays one process: it is never inside itself.
        sessions.removeAll { $0.process == process }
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
