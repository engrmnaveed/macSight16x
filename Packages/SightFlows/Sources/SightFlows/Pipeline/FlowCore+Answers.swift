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
        var made: [Bool: FlowJoined] = [:]
        for connection in held {
            take(answer, forHeld: connection, &made, at: moment)
        }
        putRight(process, answer)
        // An answer that nothing here waited for, as after an erase, tells nothing.
        let isAwaited = exitChecks.removeValue(forKey: process) != nil || !held.isEmpty
        if isAwaited, waiting.connections(of: process).isEmpty {
            noteExit(of: process, answer)
        }
        if !waiting.connections(of: process).isEmpty {
            asks.ask(process, at: moment.elapsed + limits.askAgain)
        } else if hasProvisional(of: process) {
            asks.ask(process, at: moment.elapsed + limits.askForFinal)
        }
    }

    /// Takes an answer in for one held connection. `made` has the attributions it gave the others already, by whether
    /// they were first reported inside a gap of the process stream.
    private mutating func take(
        _ answer: FlowAnswer,
        forHeld connection: ConnectionID,
        _ made: inout [Bool: FlowJoined],
        at moment: FlowMoment
    ) {
        waiting.change(connection) { $0.answer = answer }
        guard let flow = waiting[connection],
              let joined = try? made[flow.isInsideProcessGap] ?? FlowJoined(attribution(of: flow, answer))
        else {
            _ = waiting.release(connection)
            return counts.recordsRefused += 1
        }
        made[flow.isInsideProcessGap] = joined
        let decision = decision(for: joined.attribution)
        if decision.isSettled {
            write(flow, joined, decision, at: moment)
        }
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
