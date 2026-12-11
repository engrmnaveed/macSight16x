// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The engine over seeded random streams, held after every event to the reference model, which works each session out
/// plainly. A failure names the seed that makes it. `SIGHT_FUZZ_SEED` sets the first seed and `SIGHT_FUZZ_COUNT` the
/// number of streams; to repeat one, run with its seed and a count of 1.
@Suite("Session engine on random streams")
struct SessionEnginePropertyTests {
    static let defaultCount = 300

    static let histories: [SessionStreamHistory] = {
        let environment = ProcessInfo.processInfo.environment
        let first = environment["SIGHT_FUZZ_SEED"].flatMap { UInt64($0) } ?? 0
        let count = environment["SIGHT_FUZZ_COUNT"].flatMap { Int($0) } ?? defaultCount
        return (first ..< first + UInt64(max(0, count))).map { SessionStreamHistory(seed: $0) }
    }()

    @Test func `every generated stream keeps the contract`() {
        var broken: [String] = []
        for history in Self.histories {
            let found = ProcessStreamAudit.violations(
                in: history.world.events,
                capabilities: .demo,
                personUserID: 501,
                finished: true
            )
            if let first = found.first {
                broken.append("seed \(history.seed): \(first.rule) at \(first.index)")
            }
        }
        #expect(broken.isEmpty, "\(broken.prefix(5))")
    }

    @Test func `after every event, the engine equals the reference model`() {
        var mismatches: [String] = []
        var reached: [String: Int] = [:]
        for history in Self.histories {
            var run = Run(history: history)
            for (index, event) in history.world.events.enumerated() {
                run.apply(event, then: history.registryChanges[index])
                if let problem = run.compare() {
                    mismatches.append("seed \(history.seed), event \(index): \(problem)")
                    break
                }
            }
            run.engine.settle()
            run.reference.settle()
            if let problem = run.compare() ?? run.invariants(history) {
                mismatches.append("seed \(history.seed), at the end: \(problem)")
            }
            for name in history.cases.union(run.cases) {
                reached[name, default: 0] += 1
            }
        }
        #expect(mismatches.isEmpty, "\(mismatches.prefix(5))")
        // Each hard case is reached by a share of the streams (the counts are printed for the record).
        let cases = [
            "pid reused", "parent exits before its children", "names an exited parent", "names a parent past its time",
            "child runs its parent's program",
            "an agent runs another in its place", "changed folder", "registry changed",
            "registry changed inside a moment",
            "33-deep chain",
            "a session ended", "a member outlived its session", "a session dropped", "memory dropped a process",
            "an answer in doubt", "a chain possibly incomplete",
        ]
        let enough = min(5, Self.histories.count / 20)
        for name in cases {
            #expect(
                reached[name, default: 0] >= enough,
                "\(name): \(reached[name, default: 0]) of \(Self.histories.count)"
            )
        }
        print(
            "Session engine streams reaching each case, of \(Self.histories.count):",
            reached.sorted { $0.key < $1.key }
        )
    }

    @Test func `the same stream gives the same sessions, and so do its moments in any order`() {
        var differences: [String] = []
        for history in Self.histories {
            let once = Self.final(history.world.events, history)
            let shuffled = Self.final(history.permuted(seed: history.seed &+ 7), history)
            if history.seed % 10 == 0, once.sessions != Self.final(history.world.events, history).sessions {
                differences.append("seed \(history.seed): two runs differ")
            } else if once.sessions != shuffled.sessions || once.tracked.keys != shuffled.tracked.keys {
                differences.append("seed \(history.seed): its moments shuffled give other sessions")
            } else if once.eventsAfterSettle + shuffled.eventsAfterSettle > 0 {
                differences.append("seed \(history.seed): events came at a moment already settled")
            }
        }
        #expect(differences.isEmpty, "\(differences.prefix(5))")
    }

    /// The engine after a stream. A shuffled stream keeps every registry change after the same event count, since
    /// no moment is shuffled across one.
    static func final(_ events: [ProcessEvent], _ history: SessionStreamHistory) -> Engine {
        var engine = Engine.fixture(limits: history.limits, opened: false)
        for (index, event) in events.enumerated() {
            engine.apply(event)
            if let change = history.registryChanges[index] {
                engine.replaceRecognizer(change)
            }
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
    var dropped: Set<SessionRoot> = []
    var cases: Set<String> = []

    init(history: SessionStreamHistory) {
        engine = Engine.fixture(limits: history.limits, opened: false)
        reference = SessionReferenceModel(limits: history.limits)
        limit = history.limits.endedSessionLimit
        ampleMemory = history.limits.memoryCapacity == nil
    }

    mutating func apply(_ event: ProcessEvent, then change: AgentMatcher?) {
        engine.apply(event)
        reference.apply(event)
        if let change {
            engine.replaceRecognizer(change)
            reference.replaceRecognizer(change)
        }
    }

    /// What differs between the engine and the reference, or `nil`.
    mutating func compare() -> String? {
        for (root, session) in engine.sessions {
            guard let expected = reference.sessions[root] else { return "a session the reference does not hold" }
            let kept = SessionReferenceModel.Expected(session)
            if kept != expected {
                return "a session differs: \(Self.difference(kept, expected))"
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
        if engine.tracked.count != reference.answers.count
            || reference.answers.contains(where: { engine.answer(for: $0.key)?.attribution != $0.value })
        {
            return "the answers differ"
        }
        if engine.memory.entries != reference.memory.entries || engine.memory.evictions != reference.memory.evictions
            || engine.memory.chains != reference.memory.chains
        {
            return "the memories differ"
        }
        return nil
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
        // An ended session takes no new agent process, unless the memory let go of what it knew of the session.
        if session.life.isEnded, session.counts.agentMembersRunning > 0, engine.memory.evictions == 0 {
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

    static func difference(
        _ kept: SessionReferenceModel.Expected,
        _ expected: SessionReferenceModel.Expected
    ) -> String {
        let fields: [(String, Bool)] = [
            ("firstSeen", kept.firstSeen == expected.firstSeen),
            ("firstSeenIsStart", kept.firstSeenIsStart == expected.firstSeenIsStart),
            ("host", kept.host == expected.host), ("project", kept.project == expected.project),
            ("chain", kept.chain == expected.chain), ("replaced", kept.replaced == expected.replaced),
            ("rootNowIn", kept.rootNowIn == expected.rootNowIn),
            ("activity", kept.latestActivity == expected.latestActivity), ("joined", kept.joined == expected.joined),
            ("life", kept.life == expected.life), ("end", kept.end == expected.end),
            ("running", kept.membersRunning == expected.membersRunning),
            ("agentRunning", kept.agentMembersRunning == expected.agentMembersRunning),
        ]
        return fields.filter { !$0.1 }.map(\.0).joined(separator: ", ")
    }
}
