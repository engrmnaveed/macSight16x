// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// The agent processes of the sessions going on: the processes the seam asks the process provider to watch most
/// closely, so that its fork watch catches the short-lived children they start (architecture §16.9).
///
/// Pure. An agent process is a running process whose latest answer names a session going on, and that is the
/// session's root or runs the session's agent, as the recognizer says, its key compared byte for byte. It holds keys
/// only: no path, no name.
///
/// It looks at a process again only once the engine has worked out its answer: a process reported at a moment is
/// looked at once that moment has ended (an event of a later moment, a gap, a marker or a settle), and every process
/// reported in a run once the run has ended. A change of registry file restates every running process, so after one
/// every running process is looked at once the engine has resolved everything; and a process a resync or a second
/// opening leaves out exits with no event of its own, so once everything is resolved what no longer runs leaves the
/// focus. Its cost per event stays fixed.
struct SessionFocus: Sendable {
    /// Each agent process, and the session it is an agent process of.
    private(set) var agentProcesses: [ProcessKey: SessionRoot] = [:]
    /// The moment of the latest event outside a run.
    private var moment: Date?
    /// The processes reported at `moment`, or in a run, whose answers may not be worked out yet.
    private var waiting: [ProcessKey] = []
    /// The processes whose answers are worked out and that are still to be looked at.
    private var ready: [ProcessKey] = []
    /// Whether every running process is to be looked at once everything is resolved.
    private var lookAtAll = false

    /// Notes a process event the engine took, inside a run or not.
    mutating func note(_ event: ProcessEvent, inRun: Bool) {
        let process: ObservedProcess
        switch event {
        case let .appeared(record), let .changed(record), let .exited(record):
            process = record
        case .gap, .resynchronized, .firstPassEnded:
            return
        }
        let time = process.exit?.time ?? process.lastSeen
        if !inRun {
            if let moment, time != moment {
                ready += waiting
                waiting.removeAll(keepingCapacity: true)
            }
            moment = time
        }
        waiting.append(process.key)
    }

    /// Notes that every running process is to be looked at again: the registry file changed.
    mutating func noteEveryProcessRestated() {
        lookAtAll = true
    }

    /// Looks at the processes whose answers the engine has worked out: those of the moments that have ended, or, when
    /// `everythingResolved`, every process noted, and after a change of file every running process. Those
    /// `answeredAgain` had no news of their own: a program above them was read late.
    mutating func update(
        from engine: SessionEngine<some SessionAgentRecognizer>,
        answeredAgain: Set<ProcessKey>,
        everythingResolved: Bool
    ) {
        ready += answeredAgain
        if everythingResolved {
            ready += waiting
            waiting.removeAll(keepingCapacity: true)
            if lookAtAll {
                lookAtAll = false
                ready += engine.table.processes.lazy.filter { $0.exit == nil }.map(\.key)
            }
        }
        for key in ready {
            look(at: key, in: engine)
        }
        ready.removeAll(keepingCapacity: true)
        // A resync, or a second opening, ends what it leaves out with no event for it: once everything is resolved,
        // what no longer runs leaves the focus. Its cost is the focus's size.
        if everythingResolved {
            agentProcesses = agentProcesses.filter { engine.table.isRunning($0.key) }
        }
    }

    /// The agent processes of the sessions going on in `sessions`.
    func focus(in sessions: [SessionRoot: AgentSession]) -> Set<ProcessKey> {
        Set(agentProcesses.compactMap { key, root in
            sessions[root].flatMap { $0.life.isEnded ? nil : key }
        })
    }

    private mutating func look(at key: ProcessKey, in engine: SessionEngine<some SessionAgentRecognizer>) {
        guard let record = engine.table.process(key), record.exit == nil,
              let root = engine.answer(for: key)?.attribution.session,
              let session = engine.sessions[root], !session.life.isEnded,
              key == root.process
              || SessionMember.Role(match: engine.recognizer.sessionRoot(record), in: root) == .runsTheAgent
        else {
            agentProcesses[key] = nil
            return
        }
        agentProcesses[key] = root
    }
}
