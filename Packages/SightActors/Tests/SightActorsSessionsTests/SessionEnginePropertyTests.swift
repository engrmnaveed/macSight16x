// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The engine over seeded random streams, held after every event to the reference model, which works each session out
/// plainly and states on its own when the doubt of a change of file ends, and to what must hold whatever both say: each
/// answer of a running agent process names a session the engine keeps going on, and a session kept at a change of file
/// never reads its chain as complete again. A failure names the seed that makes it.
/// `SIGHT_FUZZ_SEED` sets the first seed and `SIGHT_FUZZ_COUNT` the number of streams; to repeat one, run with its seed
/// and a count of 1.
///
/// The tests that take long over these streams, here and in other suites, give way after each one (`Task.yield()`).
/// Tests share one pool of threads, one a core: on a machine with three cores, three of these at once would otherwise
/// keep every other test from going on until they end.
@Suite("Session engine on random streams")
struct SessionEnginePropertyTests {
    static let defaultCount = 300

    static let histories: [SessionStreamHistory] = {
        let environment = ProcessInfo.processInfo.environment
        let first = environment["SIGHT_FUZZ_SEED"].flatMap { UInt64($0) } ?? 0
        let count = environment["SIGHT_FUZZ_COUNT"].flatMap { Int($0) } ?? defaultCount
        return (first ..< first + UInt64(max(0, count))).map { SessionStreamHistory(seed: $0) }
    }()

    @Test func `every generated stream keeps the contract, with its resyncs and without falling behind`() {
        var broken: [String] = []
        for history in Self.histories {
            for stream in history.streams {
                let found = ProcessStreamAudit.violations(
                    in: stream.events,
                    capabilities: .demo,
                    personUserID: 501,
                    finished: stream.isWhole
                )
                if let first = found.first {
                    broken.append("seed \(history.seed), \(stream.name): \(first.rule) at \(first.index)")
                }
            }
        }
        #expect(broken.isEmpty, "\(broken.prefix(5))")
    }

    @Test func `after every event, the engine equals the reference model`() async {
        var mismatches: [String] = []
        var reached: [String: Int] = [:]
        for history in Self.histories {
            await Task.yield()
            var run = Run(history: history)
            for (index, event) in history.events.enumerated() {
                run.apply(event, then: history.ownerSteps(after: index))
                if let problem = run.compare() ?? run.agentProcessesInKeptSessions() {
                    mismatches.append("seed \(history.seed), event \(index): \(problem)")
                    break
                }
            }
            run.engine.settle()
            run.reference.settle()
            if let problem = run.compare() ?? run.agentProcessesInKeptSessions() ?? run.invariants(history) {
                mismatches.append("seed \(history.seed), at the end: \(problem)")
            }
            for name in history.cases.union(run.cases).union(run.reference.doubt.met) {
                reached[name, default: 0] += 1
            }
        }
        #expect(mismatches.isEmpty, "\(mismatches.prefix(5))")
        // Each hard case is reached by a share of the streams (the counts are printed for the record).
        let cases = [
            "pid reused", "parent exits before its children", "names an exited parent", "names a parent past its time",
            "child runs its parent's program", "an agent runs another in its place", "changed folder",
            "registry changed", "registry changed inside a moment", "a gap",
            "the owner settled while the stream was quiet",
            "a resync", "a resync voided by falling behind again", "a resync left out an exit",
            "a change waited for the next moment", "a change waited after a gap", "33-deep chain", "an end timed",
            "a session ended", "a member outlived its session", "a session dropped", "memory dropped a process",
            "an answer in doubt", "a chain possibly incomplete", "an agent process in a session of its own",
            "an agent process in a session inside one the engine never kept",
            "after a change, a chain reads complete", "after a change, a chain keeps the change's doubt alone",
            "after a change, an answer of no session not in doubt", "a session kept at a change",
            "after a change, a walk met the change's very microsecond", "a start shares the latest start's microsecond",
            "a start reads earlier than the latest", "a change put a kept answer's chain in doubt",
            "a change put a kept answer of no session in doubt", "a kept answer of no session left its doubt",
            "a kept answer of no session stayed in doubt", "after a change, no session known below one read before it",
            "after a change, a process above left an agent of the file in use",
        ] + SessionStreamHistory.secondOpeningCases
        let enough = min(5, Self.histories.count / 20)
        for name in cases {
            let streams = reached[name, default: 0]
            #expect(streams >= enough, "\(name): \(streams) of \(Self.histories.count)")
        }
        print(
            "Session engine streams reaching each case, of \(Self.histories.count):",
            reached.sorted { $0.key < $1.key }
        )
    }

    @Test func `the same stream gives the same sessions, and so do its moments in any order`() async {
        var differences: [String] = []
        for history in Self.histories {
            await Task.yield()
            let once = Self.final(history.events, history)
            let shuffled = Self.final(history.permuted(seed: history.seed &+ 7), history)
            if history.seed % 10 == 0, once.sessions != Self.final(history.events, history).sessions {
                differences.append("seed \(history.seed): two runs differ")
            } else if once.sessions != shuffled.sessions || once.doubts != shuffled.doubts {
                differences.append("seed \(history.seed): its moments shuffled give other sessions")
            } else if once.eventsAfterSettle + shuffled.eventsAfterSettle > 0 {
                differences.append("seed \(history.seed): events came at a moment already settled")
            }
        }
        #expect(differences.isEmpty, "\(differences.prefix(5))")
    }

    /// The engine after a stream. A shuffled stream keeps every registry change and every settle of the owner after the
    /// same event count, since no moment is shuffled across one, and a settle comes only at a moment's end.
    static func final(_ events: [ProcessEvent], _ history: SessionStreamHistory) -> Engine {
        var engine = Engine.fixture(limits: history.limits, opened: false)
        for (index, event) in events.enumerated() {
            engine.apply(event)
            engine.take(history.ownerSteps(after: index))
        }
        engine.settle()
        return engine
    }
}

/// One stream through the engine and the reference side by side, and what each must keep to.
private struct Run {
    var engine: Engine
    var reference: SessionReferenceModel
    let limit: Int
    let ampleMemory: Bool
    var firstSeen: [SessionRoot: Date] = [:]
    var ends: [SessionRoot: AgentSession.End] = [:]
    var endWatch = SessionEndWatch()
    var dropped: Set<SessionRoot> = []
    /// Every session known to have ended, kept or not.
    var endedSeen: Set<SessionRoot> = []
    /// The ended sessions whose chain the memory dropped at some point, and with it their mark.
    var markLost: Set<SessionRoot> = []
    /// For each ended session, the memory's count of dropped processes when the session was first known to have ended.
    var knownEndedAt: [SessionRoot: Int] = [:]
    var evictionsAtLastLook = 0
    /// Every session the engine kept when the registry file changed: none reads its chain as complete again.
    var keptAtChange: Set<SessionRoot> = []
    /// What a gap changed that it must not.
    var gapProblem: String?
    var cases: Set<String> = []

    init(history: SessionStreamHistory) {
        engine = Engine.fixture(limits: history.limits, opened: false)
        reference = SessionReferenceModel(limits: history.limits)
        limit = history.limits.endedSessionLimit
        ampleMemory = history.limits.memoryCapacity == nil
    }

    mutating func apply(_ event: ProcessEvent, then steps: [SessionStreamHistory.OwnerStep]) {
        // A gap ends the moment under way, as a settle does, and nothing else: it ends no session and gives no
        // process an exit. (One that comes first after a second opening has the engine read the opening, which may.)
        var settledOnly: Engine?
        if case .gap = event, !engine.reopeningWaits {
            settledOnly = engine
            settledOnly?.settle()
        }
        engine.apply(event)
        if let settledOnly {
            gapProblem = gapProblem ?? Self.gapChanged(engine, from: settledOnly)
        }
        reference.apply(event)
        for step in steps {
            switch step {
            case .settle:
                engine.settle()
                reference.settle()
            case let .change(recognizer):
                if recognizer.identity != engine.recognizer.identity {
                    keptAtChange.formUnion(engine.sessions.keys)
                }
                engine.replaceRecognizer(recognizer)
                reference.replaceRecognizer(recognizer)
                if engine.restatesAwaitNextMoment {
                    cases.insert("a change waited for the next moment")
                    if case .gap = event {
                        cases.insert("a change waited after a gap")
                    }
                }
            case .subscribeAgain:
                engine.beginOpening(after: SessionStreamHistory.endReason)
                reference.subscribeAgain(after: SessionStreamHistory.endReason)
            }
        }
    }

    /// What a gap changed beyond what settling the moment changes, or `nil`: it may count itself against sessions and
    /// let go of exits past their time, nothing more.
    static func gapChanged(_ engine: Engine, from settled: Engine) -> String? {
        if Set(engine.sessions.keys) != Set(settled.sessions.keys) {
            return "a gap started or dropped a session"
        }
        let ended = engine.sessions.filter { root, session in
            session.life != settled.sessions[root]?.life || session.end != settled.sessions[root]?.end
        }
        if !ended.isEmpty {
            return "a gap ended a session"
        }
        let exited = engine.table.processes.filter { $0.exit != nil }
        if exited.contains(where: { settled.table.process($0.key)?.exit == nil }) {
            return "a gap gave a process an exit"
        }
        return nil
    }

    /// What differs between the engine and the reference, or `nil`.
    mutating func compare() -> String? {
        noteEndedSessions()
        return gapProblem ?? reference.doubt.problem ?? endWatch.check(engine) ?? compareSessions() ?? compareAnswers()
    }

    /// How the sessions the engine keeps differ from the reference's, or `nil`.
    mutating func compareSessions() -> String? {
        for (root, session) in engine.sessions {
            guard let expected = reference.sessions[root] else { return "a session the reference does not hold" }
            let kept = SessionReferenceModel.Expected(session)
            if kept != expected {
                return "a session differs: \(SessionReferenceModel.Expected.difference(kept, expected))"
            }
            if let problem = history(of: session) {
                return problem
            }
            note(session)
        }
        let missing = reference.sessions.filter { engine.sessions[$0.key] == nil }
        // A session is dropped only once it has ended, and never goes on again. (That none had a member running when it
        // was dropped is a test of its own: a process can name a dropped session later, as after a registry change.)
        if missing.contains(where: { !$0.value.life.isEnded }) {
            return "a session going on was dropped"
        }
        if missing.count != engine.endedSessionsDropped {
            return "dropped \(engine.endedSessionsDropped), missing \(missing.count)"
        }
        dropped.formUnion(missing.keys)
        let endedIdle = engine.sessions.values.count { $0.life.isEnded && $0.counts.membersRunning == 0 }
        if endedIdle > limit {
            return "\(endedIdle) ended sessions kept over a limit of \(limit)"
        }
        return nil
    }

    /// How the engine's answers and memory differ from the reference's, or `nil`.
    func compareAnswers() -> String? {
        if engine.tracked.count != reference.answers.count
            || reference.answers.contains(where: { engine.answer(for: $0.key)?.attribution != $0.value })
        {
            return "the answers differ"
        }
        if reference.doubts.contains(where: { engine.answer(for: $0.key)?.mayHaveLostSession != $0.value }) {
            return "the answers differ in whether they may have lost a session"
        }
        if engine.memory.entries != reference.memory.entries || engine.memory.evictions != reference.memory.evictions
            || engine.memory.chains != reference.memory.chains
        {
            return "the memories differ"
        }
        return nil
    }

    /// Wherever the engine has resolved a running process's latest record and the recognizer says the process runs an
    /// agent, the process is in a session of that agent that the engine keeps going on: its own, or one it joined.
    /// Never in a session the engine does not keep, as an agent run again under a session that ended unseen would be,
    /// and never in one that ended, unless the memory let go of what it knew of that session. And no session the engine
    /// kept when the registry file changed reads its chain as complete again.
    mutating func agentProcessesInKeptSessions() -> String? {
        guard !engine.isInRun else { return nil }
        noteEndedSessions()
        if keptAtChange.contains(where: { engine.sessions[$0]?.chain.isComplete == true }) {
            return "a session kept at a change of file reads its chain as complete"
        }
        if !keptAtChange.isEmpty {
            cases.insert("a session kept at a change")
        }
        for record in engine.table.processes where record.exit == nil && engine.news[record.key] == nil {
            if let match = engine.recognizer.sessionRoot(record), let problem = place(of: record.key, running: match) {
                return problem
            }
        }
        return nil
    }

    /// What is wrong with where a running process of an agent is, or `nil`.
    mutating func place(of process: ProcessKey, running match: AgentMatch) -> String? {
        guard let answer = engine.answer(for: process)?.attribution else {
            return "a running agent process the engine never resolved"
        }
        guard let named = answer.session, named.agent.rawValue.utf8.elementsEqual(match.agent.rawValue.utf8) else {
            return "a running agent process is not in a session of its agent"
        }
        let markMayBeLost = markLost.contains(named)
        guard let session = engine.sessions[named] else {
            return markMayBeLost ? nil : "a running agent process is in a session the engine does not keep"
        }
        guard named.process == process else {
            return session.life.isEnded && !markMayBeLost ? "a running agent process is in a session that ended" : nil
        }
        cases.insert("an agent process in a session of its own")
        if session.chain.sessions.last.map({ firstSeen[$0] == nil && engine.sessions[$0] == nil }) == true {
            cases.insert("an agent process in a session inside one the engine never kept")
        }
        return session.life.isEnded ? "a running root's session ended" : nil
    }

    /// Notes every session known to have ended, and those whose chain, and so whose mark, the memory may have dropped:
    /// it lacked the chain when the session was known to have ended (a session past the one limit, or one whose
    /// processes were dropped before), or it has dropped a process since, which may have let the chain go and a later
    /// walk hold it again without the mark. A chain let go only because the table let go of every process in the
    /// session exempts nothing: no walk can reach that session then.
    mutating func noteEndedSessions() {
        for (root, session) in engine.sessions where session.life.isEnded {
            endedSeen.insert(root)
        }
        endedSeen.formUnion(dropped)
        for tracked in engine.tracked.values {
            guard let named = tracked.answer.session else { continue }
            if engine.sessions[named] == nil, !engine.table.isRunning(named.process) {
                endedSeen.insert(named)
            }
        }
        // A session first seen ended now may have ended at any time since the last look: count from then.
        let evictions = engine.memory.evictions
        for root in endedSeen where !markLost.contains(root) {
            let known = knownEndedAt[root] ?? evictionsAtLastLook
            knownEndedAt[root] = known
            if engine.memory.chain(of: root) == nil || evictions > known {
                markLost.insert(root)
            }
        }
        evictionsAtLastLook = evictions
    }

    /// What a session's history must keep to: one start, at most one end, and, once ended, no new agent process.
    mutating func history(of session: AgentSession) -> String? {
        let root = session.root
        if let first = firstSeen[root], first != session.firstSeen || dropped.contains(root) {
            return "a session started twice"
        }
        firstSeen[root] = session.firstSeen
        if let end = ends[root], end != session.end {
            return "a session ended twice"
        }
        ends[root] = session.end
        // An ended session takes no new agent process, unless the memory dropped what it knew of the session, or
        // never held it (a session past the one limit of 32 links, which no walk remembers).
        if session.life.isEnded, session.counts.agentMembersRunning > 0, !markLost.contains(root) {
            return "an ended session has a running process of its agent"
        }
        return nil
    }

    /// What holds once a stream is settled.
    mutating func invariants(_: SessionStreamHistory) -> String? {
        let inTable = Set(engine.table.processes.map(\.key))
        if !Set(engine.memory.entries.keys).isSubset(of: inTable) || !Set(engine.tracked.keys).isSubset(of: inTable) {
            return "the memory or the engine holds a process the table let go of"
        }
        if engine.eventsAfterSettle > 0 {
            return "\(engine.eventsAfterSettle) events came at a moment already settled"
        }
        if ampleMemory, engine.memory.evictions > 0 {
            return "the memory dropped a process with room for every process"
        }
        if engine.memory.evictions > 0 {
            cases.insert("memory dropped a process")
        }
        if engine.tracked.values.contains(where: \.mayHaveLostSession) {
            cases.insert("an answer in doubt")
        }
        if engine.endedSessionsDropped > 0 {
            cases.insert("a session dropped")
        }
        if endWatch.held > 0 {
            cases.insert("an end timed")
        }
        return nil
    }

    mutating func note(_ session: AgentSession) {
        if session.life.isEnded {
            cases.insert("a session ended")
        }
        if case let .ended(stillRunning) = session.life, stillRunning > 0 {
            cases.insert("a member outlived its session")
        }
        if !session.chain.isComplete {
            cases.insert("a chain possibly incomplete")
        }
    }
}
