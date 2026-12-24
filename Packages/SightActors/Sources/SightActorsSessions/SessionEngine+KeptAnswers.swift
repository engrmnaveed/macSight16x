// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The answers kept for processes that had exited when the registry file changed (actors-and-agents §4, "End").
///
/// Only a running process is resolved again, so that no session is claimed that nobody saw: such an answer stays the
/// one a file used before gave, and that file may have missed a session above the process.
extension SessionEngine {
    /// Puts the answer kept for each process no longer running in the doubt a change of registry file brings, at once.
    /// An answer in a session keeps it for good, in its chain. One of no session keeps it until the moment under way is
    /// resolved, and then only if a session may have been missed (`askKeptAnswers()`).
    mutating func doubtKeptAnswers() {
        var index = tracked.startIndex
        while index != tracked.endIndex {
            if !table.isRunning(tracked[index].key) {
                tracked.values[index].takeDoubt()
                keptAnswersWait = keptAnswersWait || tracked.values[index].doubtWaits
            }
            tracked.formIndex(after: &index)
        }
    }

    /// Asks, for each answer of no session kept over a change of file, whether that change can have shown a session
    /// missed, and ends the doubt of those for which it cannot. The answer itself stays as it was.
    ///
    /// It is asked when the moment under way is resolved, not at the change, so that it comes out the same wherever in
    /// the moment the change came.
    mutating func askKeptAnswers() {
        guard keptAnswersWait else { return }
        keptAnswersWait = false
        var index = tracked.startIndex
        while index != tracked.endIndex {
            if tracked.values[index].doubtWaits {
                let mayHaveMissed = resolver.mayHaveMissedSession(of: tracked[index].key, in: table, memory: memory)
                tracked.values[index].mayHaveLostSession = mayHaveMissed
                tracked.values[index].doubtWaits = false
            }
            tracked.formIndex(after: &index)
        }
    }
}

extension SessionEngine {
    /// Whether a process had exited before the file in use made its program known as an agent. If a program read late
    /// moves it into another session, it is worked out again (`SessionEngine+DecidingAgain`), but still as under the
    /// file used while it ran: it began no session that anybody saw.
    func exitedUnknown(_ record: ObservedProcess) -> Bool {
        record.exit != nil && notes[record.key]?.isKnownAgent == false
    }

    /// The table, with nothing known of the program that one process ran.
    struct TableWithoutProgram: ProcessTable {
        let table: ProcessTableState
        let process: ProcessKey

        func process(_ key: ProcessKey) -> ObservedProcess? {
            guard key == process, var record = table.process(key) else { return table.process(key) }
            record.executablePath = .unknown(.notReported)
            record.signing = .unknown(.notReported)
            return record
        }

        func started(_ earlier: ProcessKey, before later: ProcessKey) -> Bool {
            table.started(earlier, before: later)
        }

        func past(of key: ProcessKey) -> ProcessPast {
            table.past(of: key)
        }
    }
}

extension SessionEngine.Tracked {
    /// Says that the answer may have missed a session: its chain may be incomplete from now on; or, when it names no
    /// session, there may have been one, until that is asked about. One that was in doubt before stays so whatever the
    /// answer to that, since the doubt had another cause, or an earlier change of file showed a session missed.
    mutating func takeDoubt() {
        guard var chain = answer.enclosing else {
            doubtWaits = doubtWaits || !mayHaveLostSession
            mayHaveLostSession = true
            return
        }
        chain.isComplete = false
        answer = Attribution(
            process: answer.process,
            actor: answer.actor,
            enclosing: chain,
            link: answer.link,
            walkEnd: answer.walkEnd,
            responsibility: answer.responsibility
        )
    }
}
