// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// The order the seam lists sessions in: an outer session before every session that names it among its bounds, and
/// otherwise a total order, so that the same sessions are always listed alike.
enum SessionOrder {
    /// The sessions, each after every one of them that it names among its bounds.
    ///
    /// Sessions are taken oldest root first (by its start, then its pid, then the agent key's bytes, then the kind of
    /// rule), and each is placed after the sessions it names that are also listed. A session's bounds name sessions
    /// whose roots started no later than its own, so this rarely moves one; it does for a session its root left by
    /// running another agent in its place, which has the same root process. Bounds that name each other, which the
    /// engine never makes, are broken by the total order rather than looped on.
    static func outerFirst(_ sessions: some Collection<AgentSession>) -> [AgentSession] {
        let sorted = sessions.sorted { comesFirst($0.root, $1.root) }
        let byRoot = Dictionary(sorted.map { ($0.root, $0) }, uniquingKeysWith: { first, _ in first })
        var placed: Set<SessionRoot> = []
        var visiting: Set<SessionRoot> = []
        var result: [AgentSession] = []
        result.reserveCapacity(sorted.count)

        func place(_ session: AgentSession) {
            let root = session.root
            guard !placed.contains(root), visiting.insert(root).inserted else { return }
            for bound in session.bounds {
                if let outer = byRoot[bound] {
                    place(outer)
                }
            }
            visiting.remove(root)
            placed.insert(root)
            result.append(session)
        }

        for session in sorted {
            place(session)
        }
        return result
    }

    /// A total order of sessions: by their roots' start, then pid, then the agent key's bytes, then the kind of rule.
    static func comesFirst(_ lhs: SessionRoot, _ rhs: SessionRoot) -> Bool {
        if lhs.process != rhs.process {
            return (lhs.process.startMicroseconds, lhs.process.pid) < (rhs.process.startMicroseconds, rhs.process.pid)
        }
        let left = Array(lhs.agent.rawValue.utf8)
        let right = Array(rhs.agent.rawValue.utf8)
        if left != right {
            return left.lexicographicallyPrecedes(right)
        }
        return lhs.rule < rhs.rule
    }
}
