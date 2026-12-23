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
    /// a browser's, a provisional answer already handed over is replaced once by the final one, and an exit is noted.
    mutating func take(_ answer: FlowAnswer, of process: ProcessKey, at moment: FlowMoment) {
        asks.finish()
        let held = waiting.connections(of: process)
        // One answer says the same of all of them, so a process that opens thousands is stored in memory once.
        var made: [Bool: FlowAttribution] = [:]
        for connection in held {
            take(answer, forHeld: connection, &made, at: moment)
        }
        if answer.isFinal {
            for connection in open.provisional(of: process) where room >= 1 {
                revise(connection, answer)
            }
        }
        // An answer that nothing here waited for, as after an erase, tells nothing.
        let isAwaited = exitChecks.remove(process) != nil || !held.isEmpty
        if isAwaited, waiting.connections(of: process).isEmpty {
            noteExit(of: process, answer)
        }
        if !waiting.connections(of: process).isEmpty {
            asks.ask(process, at: moment.elapsed + limits.askAgain)
        } else if !open.provisional(of: process).isEmpty {
            asks.ask(process, at: moment.elapsed + limits.askForFinal)
        }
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

    /// Replaces a provisional answer by the final one. The far end stays only if it was kept and still may be.
    private mutating func revise(_ connection: ConnectionID, _ answer: FlowAnswer) {
        guard let flow = open[connection], let process = flow.process else { return }
        let joinFlags = flow.joinFlags.subtracting([.provisional, .afterWait, .mayHaveLostSession])
        let circumstances = FlowJoiner.Circumstances(
            joinFlags: joinFlags.union(.revised),
            rootRunning: answer.answer?.attribution.session.flatMap { sessions.isRootRunning($0) }
        )
        guard let attribution = try? joiner.attribution(of: .known(process), answer, circumstances) else {
            return counts.recordsRefused += 1
        }
        let keepsFarEnd = flow.farEnd != nil && decision(for: attribution).isKept
        guard let revision = try? FlowRevision(
            connection: connection,
            attribution: attribution,
            keepsFarEnd: keepsFarEnd
        ) else { return counts.recordsRefused += 1 }
        counts.revisions += 1
        if flow.farEnd != nil, !keepsFarEnd {
            counts.farEndsTakenBack += 1
        }
        queue.append(.change(.revised(revision), actor: flow.actor))
        open.revise(
            connection,
            actor: attribution.actor.key,
            joinFlags: attribution.joinFlags,
            keepsFarEnd: keepsFarEnd
        )
    }

    /// Hands over a process's exit, after the connection that names it. The store leaves out the exit of any other.
    private mutating func noteExit(of process: ProcessKey, _ answer: FlowAnswer) {
        guard room >= 1, let exit = answer.records.first?.exit, let offset = sessions.offset else { return }
        let time = exit.time.addingTimeInterval(offset)
        if let item = try? FlowProcessExit(process: process, time: time, isExact: exit.isExact) {
            queue.append(.exit(item))
        }
    }
}
