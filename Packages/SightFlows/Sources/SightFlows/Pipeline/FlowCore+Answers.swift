// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// What is learned of a process after its connection was reported.
extension FlowCore {
    /// The process to ask the session seam about now, if one is due. One is asked about at a time.
    mutating func takeAsk(at moment: FlowMoment) -> ProcessKey? {
        asks.take(at: moment.elapsed)
    }

    /// Takes in what the seam said of a process: its held connections are handed over once it is known whether they are
    /// a browser's, what was handed over on a provisional answer is put right, and an exit is noted.
    mutating func take(_ answer: FlowAnswer, of process: ProcessKey, at moment: FlowMoment) {
        asks.finish()
        let held = waiting.connections(of: process)
        // One answer says the same of all of them, so a process that opens thousands is stored in memory once.
        var made: [Bool: FlowAttribution] = [:]
        for connection in held {
            take(answer, forHeld: connection, &made, at: moment)
        }
        putRight(process, answer)
        // An answer that nothing here waited for, as after an erase, tells nothing.
        let isAwaited = exitChecks.remove(process) != nil || !held.isEmpty
        if isAwaited, waiting.connections(of: process).isEmpty {
            noteExit(of: process, answer)
        }
        if !waiting.connections(of: process).isEmpty {
            asks.ask(process, at: moment.elapsed + limits.askAgain)
        } else if hasProvisional(of: process) {
            asks.ask(process, at: moment.elapsed + limits.askForFinal)
        }
    }

    /// Whether anything handed over on a provisional answer about a process may still change.
    private func hasProvisional(of process: ProcessKey) -> Bool {
        !open.provisional(of: process).isEmpty || ended.holds(process)
    }

    /// Takes an answer in for one held connection. `made` has the attributions it gave the others already, by whether
    /// they were first reported inside a gap of the process stream.
    private mutating func take(
        _ answer: FlowAnswer,
        forHeld connection: ConnectionID,
        _ made: inout [Bool: FlowAttribution],
        at moment: FlowMoment
    ) {
        waiting.change(connection) { $0.answer = answer }
        guard let flow = waiting[connection],
              let attribution = try? made[flow.isInsideProcessGap] ?? attribution(of: flow, answer)
        else {
            _ = waiting.release(connection)
            return counts.recordsRefused += 1
        }
        made[flow.isInsideProcessGap] = attribution
        let decision = decision(for: attribution)
        if decision.isSettled {
            write(flow, attribution, decision, at: moment)
        }
    }

    // MARK: - What was handed over already

    /// Puts right what was handed over on a provisional answer about a process, now that there is another.
    ///
    /// The final answer replaces the provisional one of each connection that is open, once, as there is room.
    ///
    /// Where a far end was handed over and it now may not be kept, it is taken back, whether the connection is open or
    /// over, whether there is room or not, and, when the answer names a browser, though it is not final yet. One that
    /// still waits to be written never reaches the store, and one the store has is cleared by a revision, which is
    /// written at once.
    private mutating func putRight(_ process: ProcessKey, _ answer: FlowAnswer) {
        guard answer.answer != nil, hasProvisional(of: process) else { return }
        let over = ended.flows(of: process)
        // How each was joined is all that differs between them, so the answer is made into a few attributions.
        var made: [JoinFlags: FlowAttribution] = [:]
        let provisional = open.provisional(of: process).compactMap { id in open[id].map { (id: id, flow: $0) } }
        for joinFlags in Set(provisional.map(\.flow.joinFlags) + over.map(\.joinFlags)) {
            made[joinFlags] = try? attribution(of: process, revisedFrom: joinFlags, answer)
        }
        guard let sample = made.values.first else { return counts.recordsRefused += 1 }
        let decision = decision(for: sample)
        guard answer.isFinal || decision == .browser else { return }
        var (takenBack, kept) = (0, 0)
        for (id, flow) in provisional {
            let isTakenBack = flow.farEnd != nil && !decision.isKept
            let keepsFarEnd = flow.farEnd != nil && !isTakenBack
            guard isTakenBack || (answer.isFinal && room >= 1),
                  let final = revise(id, of: flow.actor, made[flow.joinFlags], keepsFarEnd: keepsFarEnd)
            else { continue }
            open.revise(id, actor: final.actor.key, joinFlags: final.joinFlags, keepsFarEnd: keepsFarEnd)
            takenBack += isTakenBack ? 1 : 0
            kept += keepsFarEnd ? 1 : 0
        }
        for flow in over where !decision.isKept {
            let final = revise(flow.connection, of: flow.actor, made[flow.joinFlags], keepsFarEnd: false)
            takenBack += final == nil ? 0 : 1
        }
        noteUnsigned(sample, decision, connections: decision.isKept ? kept + over.count : 0)
        ended.remove(of: process)
        guard takenBack > 0 else { return }
        counts.farEndsTakenBack.afterStored += takenBack
        takeBackWhatWaits()
        isCommitDue = true
    }

    /// Hands over the revision of a connection of an actor's, and gives who it is from then on, or `nil` if the store
    /// could not hold it.
    private mutating func revise(
        _ connection: ConnectionID,
        of actor: ActorKey,
        _ attribution: FlowAttribution?,
        keepsFarEnd: Bool
    ) -> FlowAttribution? {
        guard let attribution, let revision = try? FlowRevision(
            connection: connection,
            attribution: attribution,
            keepsFarEnd: keepsFarEnd
        ) else {
            counts.recordsRefused += 1
            return nil
        }
        counts.revisions += 1
        queue.append(.change(.revised(revision), actor: actor))
        return attribution
    }

    /// Who a connection handed over with some flags is attributed to by the answer that revises it.
    private func attribution(
        of process: ProcessKey,
        revisedFrom joinFlags: JoinFlags,
        _ answer: FlowAnswer
    ) throws(FlowValueRefusal) -> FlowAttribution {
        let kept = joinFlags.subtracting([.provisional, .afterWait, .mayHaveLostSession])
        return try joiner.attribution(of: .known(process), answer, FlowJoiner.Circumstances(
            joinFlags: kept.union(.revised),
            rootRunning: answer.answer?.attribution.session.flatMap { sessions.isRootRunning($0) }
        ))
    }

    /// Takes the far ends that were taken back out of what still waits, and counts them as never stored. It is done
    /// again when a write did not succeed, since what it held waits again.
    mutating func takeBackWhatWaits() {
        let inTime = queue.takeBackFarEnds()
        counts.farEndsTakenBack.beforeStored += inTime
        counts.farEndsTakenBack.afterStored -= inTime
    }

    // MARK: - Those that are over

    /// Remembers a connection that is over, where a later answer may still take its far end back. Its process is asked
    /// about until then.
    mutating func remember(
        ended connection: ConnectionID,
        of process: ProcessKey?,
        _ actor: ActorKey,
        _ joinFlags: JoinFlags,
        at moment: FlowMoment
    ) {
        guard let process, joinFlags.contains(.provisional) else { return }
        counts.farEndsUnsettled.roomLimit += ended.add(EndedFlow(
            connection: connection, process: process, actor: actor, joinFlags: joinFlags, ended: moment.elapsed
        ))
        asks.ask(process, at: moment.elapsed + limits.askForFinal)
    }

    /// Counts connections that keep their far end by a final answer that has no signature, which will never come.
    mutating func noteUnsigned(_ final: FlowAttribution, _ decision: BrowserDecision, connections: Int = 1) {
        if decision == .kept(.path), final.process?.signing.value == nil {
            counts.farEndsUnsettled.unsigned += connections
        }
    }

    /// Stops waiting for an answer about the connections that have been over for as long as one is waited for.
    mutating func settleEnded(at moment: FlowMoment) {
        counts.farEndsUnsettled.timeLimit += ended.expire(through: moment.elapsed - limits.endedWait)
    }

    /// The last write of a quit is done: counts the far ends that are stored on an answer that was still provisional.
    mutating func countUnsettled() {
        let open = open.flows.values.count { $0.farEnd != nil && $0.joinFlags.contains(.provisional) }
        counts.farEndsUnsettled.quitting += open + ended.count
        ended = FlowEndedList(limit: limits.ended)
    }

    // MARK: - Its exit

    /// Hands over a process's exit, after the connection that names it. The store leaves out the exit of any other.
    private mutating func noteExit(of process: ProcessKey, _ answer: FlowAnswer) {
        guard room >= 1, let exit = answer.records.first?.exit, let offset = sessions.offset else { return }
        let time = exit.time.addingTimeInterval(offset)
        if let item = try? FlowProcessExit(process: process, time: time, isExact: exit.isExact) {
            queue.append(.exit(item))
        }
    }
}
