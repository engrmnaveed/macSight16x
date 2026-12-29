// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

extension SessionEngine {
    /// Brings a session's life and counts up to date, by the end rule (`SessionEndRule`).
    ///
    /// The rule is given the root's state from the table and the counts of running members the engine keeps, each
    /// once, root excluded. When it says the session ended, the engine marks it ended in its memory, so that no new
    /// agent process joins it: one that would starts a session of its own inside it. A session that has ended stays
    /// ended: a process of its agent counted in it afterwards (only when the memory could not tell it had ended) never
    /// makes it go on again.
    ///
    /// Its end is when the last process to hold it open stopped doing so, which is at the moment being resolved, since
    /// the session went on until then. If no process was seen to leave it now, the end is not known: the window from
    /// the session's first sighting, never the time an earlier process left. Once a gap counts against the session, who
    /// was the last to hold it open is not known for sure either (`AgentSession.end(leftIn:)`).
    mutating func review(_ root: SessionRoot) {
        let members = membership[root] ?? Membership()
        let rootIsRunning = table.isRunning(root.process)
        let latest = table.latest
        let gap = latestGap
        let holderExit = holderExits[root]
        var ended = false
        change(root) { session in
            session.counts.membersRunning = members.running.count
            session.counts.agentMembersRunning = members.runningTheAgent.count
            if session.life.isEnded {
                session.life = .ended(stillRunning: members.running.count - members.runningTheAgent.count)
                return
            }
            session.life = SessionEndRule.life(
                rootIsRunning: rootIsRunning,
                membersRunning: members.running.count,
                agentMembersRunning: members.runningTheAgent.count
            )
            if session.life.isEnded {
                let first = session.firstSeen
                session.end = session.end(leftIn: holderExit
                    ?? .window(lastSeen: first, foundGone: latest ?? first, isExact: false, gap: gap))
                ended = true
            }
        }
        if ended {
            endedOrder.append(root)
            memory.markEnded(root)
        }
        // Only here does an ended session come to have no member running, so only then may one be dropped.
        if members.running.isEmpty, sessions[root]?.life.isEnded == true {
            mayDropEnded = true
        }
    }

    /// Drops the ended sessions with no member running beyond the newest `endedSessionLimit`, and counts them. It looks
    /// only after a review found an ended session with no member running, so that ended sessions kept for their running
    /// members cost nothing at a moment that changes none of them.
    mutating func dropEndedOverLimit() {
        guard mayDropEnded else { return }
        mayDropEnded = false
        guard endedOrder.count > endedSessionLimit else { return }
        let droppable = endedOrder.filter { membership[$0]?.running.isEmpty ?? true }
        let excess = droppable.count - endedSessionLimit
        guard excess > 0 else { return }
        let dropping = Set(droppable.prefix(excess))
        for root in dropping {
            drop(root)
        }
        endedOrder.removeAll { dropping.contains($0) }
    }

    /// Lets go of a session everywhere: its maps, and its project in the ledger once no kept session has it. Only the
    /// program it was recognized by stays, as long as the table holds its root's record.
    mutating func drop(_ root: SessionRoot) {
        guard let session = sessions.removeValue(forKey: root) else { return }
        if table.process(root.process) != nil {
            droppedPrograms[root.process, default: []].append((root, session.rootProgram))
        }
        membership[root] = nil
        rootedAt[root.process]?.removeAll { $0 == root }
        if rootedAt[root.process]?.isEmpty == true {
            rootedAt[root.process] = nil
        }
        leaveHost(of: session)
        if session.projectID != nil, let folder = session.project.finding.folder {
            let left = (projectHolders[folder] ?? 1) - 1
            projectHolders[folder] = left > 0 ? left : nil
            if left <= 0 {
                ledger.forget(folder)
            }
        }
        endedSessionsDropped += 1
    }
}
