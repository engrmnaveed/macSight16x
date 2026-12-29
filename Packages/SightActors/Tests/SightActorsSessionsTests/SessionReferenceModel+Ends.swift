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
///
/// Once a gap counts against the session, who held it open inside the gap is not known, nor whether one that seems to
/// have held it since ever did. Then the end lies between the last moment at which the session is known to have gone on
/// and the last leaving, no earlier than the gap's end, and is exact only where the two are one. It is known to have
/// gone on when its root left; as a gap began while its root ran; and as the first gap began.
extension SessionReferenceModel {
    /// Notes, before a gap is counted, the sessions that are known to go on as it begins. Where a gap before it was not
    /// made good, the table is as of before that one and says nothing of now.
    mutating func noteKnown(asOf time: Date) {
        guard !isBehind else { return }
        for (root, expected) in sessions where !expected.life.isEnded {
            if table.isRunning(root.process) || expected.gaps.latest == nil {
                knownOn[root, default: []].append(time)
            }
        }
    }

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
            for root in sessions.keys where root.process == key {
                // What its record says of when it was there stands above what the table held before.
                knownOn[root] = (report.leftOut ? knownOn[root] ?? [] : [])
                    + [exit.isExact ? exit.time : record.lastSeen]
            }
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
        let left = holderExits[root] ?? markedInGap(
            AgentSession.End(lastSeen: firstSeen, foundGone: table.latest ?? firstSeen, isExact: false)
        )
        guard let gap = sessions[root]?.gaps.latest else { return left }
        let known = max(knownOn[root]?.max() ?? firstSeen, firstSeen)
        if left.isExact, left.foundGone == known, known >= gap.to {
            return left
        }
        var end = markedInGap(AgentSession.End(
            lastSeen: min(left.lastSeen, known), foundGone: max(left.foundGone, gap.to), isExact: false
        ))
        end.isInsideGap = end.isInsideGap || left.isInsideGap
        return end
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
