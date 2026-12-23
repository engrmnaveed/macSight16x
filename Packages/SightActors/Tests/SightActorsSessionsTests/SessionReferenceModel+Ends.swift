// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// When a session ended, stated plainly (actors-and-agents §4, "End").
///
/// A session that goes on is held open by its root or by a member that runs its agent. So the moment it ends is the
/// moment its last such process left, and its end is the latest leaving of that moment. What left at an earlier moment,
/// while another process held the session open, says nothing of its end. If nothing is known of who left, all that is
/// known is that the session went on at its first sighting and does not now.
extension SessionReferenceModel {
    /// Which sessions a process of the moment stopped holding open, and when. `session` is the one its answer names, or
    /// named last if the table let go of its final record before the moment was over.
    ///
    /// - One that exited left the sessions it was root of, and the one it ran the agent of, at its exit.
    /// - One that held a session open as a member and does not now, by its program, its answer or the file in use, left
    ///   it: at this moment if it was seen, or at some time since it was last seen if only a resync or its final record
    ///   shows it; and no later than its exit. That moment is exact only if it was seen to run another program or exit:
    ///   by its answer, the file or a signature that became known, it did nothing then.
    mutating func noteHolders(_ record: ObservedProcess, in session: SessionRoot?, report: Report) {
        let key = record.key
        let holds = session.flatMap { sessions[$0] != nil && runsAgent(record, $0) ? $0 : nil }
        if let exit = record.exit {
            note(
                sessions.keys.filter { $0.process == key || $0 == holds },
                leftIn: AgentSession.End(lastSeen: record.lastSeen, foundGone: exit.time, isExact: exit.isExact),
                insideGap: report.leftOut
            )
        }
        if let held = holding[key], held != holds {
            var window = AgentSession.End(
                lastSeen: report.since ?? report.time,
                foundGone: report.time,
                isExact: startsAreExact && report.live && report.since == nil && (report.ranAnother || report.exited)
            )
            if let exit = record.exit {
                window = AgentSession.End(
                    lastSeen: report.since ?? record.lastSeen,
                    foundGone: exit.time,
                    isExact: window.isExact && exit.isExact
                )
            }
            note([held], leftIn: window, insideGap: report.leftOut)
        }
        holding[key] = holds
    }

    /// A process whose final record the table let go of before its moment was over has no answer to work out, but it
    /// left what it held open all the same.
    mutating func noteLetGo(_ key: ProcessKey, _ report: Report) {
        guard let last = report.finalRecord else { return }
        noteHolders(last, in: answers[key]?.session, report: report)
    }

    /// A process the subscriber held that the table let go of at a resync's marker stopped holding open the sessions it
    /// held, at some time between its last sighting and the resync's moment.
    mutating func letGo(_ key: ProcessKey, lastSeen: Date, at time: Date) {
        note(
            sessions.keys.filter { $0.process == key || $0 == holding[key] },
            leftIn: AgentSession.End(lastSeen: lastSeen, foundGone: time, isExact: false),
            insideGap: true
        )
    }

    /// Keeps the latest leaving of the moment for each of these sessions.
    private mutating func note(_ left: [SessionRoot], leftIn window: AgentSession.End, insideGap: Bool) {
        var end = markedInGap(window)
        end.isInsideGap = end.isInsideGap || insideGap
        for root in left where holderExits[root].map({ $0.foundGone < end.foundGone }) ?? true {
            holderExits[root] = end
        }
    }

    /// The end of a session that went on until this moment.
    func end(of root: SessionRoot, firstSeen: Date) -> AgentSession.End {
        holderExits[root] ?? markedInGap(
            AgentSession.End(lastSeen: firstSeen, foundGone: table.latest ?? firstSeen, isExact: false)
        )
    }

    /// An end not seen exactly whose window takes in some of the latest gap may have come inside it.
    private func markedInGap(_ end: AgentSession.End) -> AgentSession.End {
        var marked = end
        if !end.isExact, let gap = latestGap, end.lastSeen < gap.to, end.foundGone > gap.from {
            marked.isInsideGap = true
        }
        return marked
    }
}

extension SessionReferenceModel.Report {
    /// The process was reported again. A fact of its program that was not known before says nothing of a new one.
    mutating func noteChange(to after: ObservedProcess, from before: ObservedProcess?) {
        replaced = replaced || before?.executablePath != after.executablePath || before?.signing != after.signing
        guard let before else { return }
        if case .known = before.executablePath, before.executablePath != after.executablePath {
            ranAnother = true
        }
        if case .known = before.signing, before.signing != after.signing {
            ranAnother = true
        }
    }

    /// The process exited. A program that only its final record gives came at some time since it was last seen before.
    mutating func noteExit(_ last: ObservedProcess, seenBefore before: ObservedProcess?) {
        exited = true
        finalRecord = last
        if let before, before.executablePath != last.executablePath || before.signing != last.signing {
            since = before.lastSeen
        }
    }
}
