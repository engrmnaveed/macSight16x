// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The program a session was recognized by, over the seeded streams, with every run of an agent told apart: a judge
/// that knows what each process ran, and when, looks at every answer after every event.
///
/// The judge asks neither the recognizer nor the engine's table. `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT` work as for
/// `SessionEnginePropertyTests`, whose streams these are. Looking at every answer after every event takes several times
/// as long as the stream, so without a count of its own it takes the first hundred.
@Suite("Session engine: the program a session was recognized by, on random streams")
struct SessionRootProgramStreamTests {
    static var histories: ArraySlice<SessionStreamHistory> {
        let all = SessionEnginePropertyTests.histories
        return all.count == SessionEnginePropertyTests.defaultCount ? all.prefix(100) : all[...]
    }

    @Test func `every answer about a session gives the one program its root ran when it was found`() async {
        var problems: [String] = []
        var reached: [String: Int] = [:]
        for history in Self.histories {
            await Task.yield()
            var engine = Engine.fixture(limits: history.limits, opened: false)
            var runs = ToldApart()
            var judge = RootProgramJudge()
            for (index, event) in history.events.enumerated() {
                engine.apply(runs.telling(event))
                engine.take(history.ownerSteps(after: index))
                if history.streamEnds.contains(index) {
                    runs.noteNewStream()
                }
                if let problem = judge.look(at: engine, runs) {
                    problems.append("seed \(history.seed), event \(index): \(problem)")
                    break
                }
            }
            engine.settle()
            if let problem = judge.look(at: engine, runs) {
                problems.append("seed \(history.seed), at the end: \(problem)")
            }
            reached.merge(judge.reached(runs), uniquingKeysWith: +)
        }
        #expect(problems.isEmpty, "\(problems.prefix(5))")
        // Each hard case is reached by some sessions (the counts are printed for the record).
        let enough = min(5, Self.histories.count / 20)
        for name in RootProgramJudge.cases {
            #expect(reached[name, default: 0] >= enough, "\(name): \(reached[name, default: 0])")
        }
        print(
            "Sessions reaching each case of the root's program, over \(Self.histories.count) streams:",
            reached.sorted { $0.key < $1.key }
        )
    }
}

/// The events of a stream with each run of an agent's program told apart from every other: one known by its signature
/// is at a path of its own, and one known by its path has a signature of its own, which is only reported with the next
/// event about the process, so that its session begins without it.
struct ToldApart {
    /// One program a process ran, from one change of program to the next.
    struct Run {
        /// What the made-up world calls it.
        let original: EngineProgram
        /// What the engine is told of it, once all of it is reported.
        let told: SessionRootProgram
        /// The agent it is, and how that is known, or `nil` for any other program.
        let agent: (key: AgentKey, rule: MatchRule)?
        /// How many gaps the stream had before it.
        var gapsBefore = 0
    }

    /// What each process ran, one after the other, as far as the subscriber was told. That includes what a resync
    /// said that another gap then made void, which no reader may go by.
    private(set) var ran: [ProcessKey: [Run]] = [:]
    /// The process of the latest event, and how many programs it had run before it.
    private(set) var latest: (process: ProcessKey, ranBefore: Int)?
    private var count = 0
    private var gaps = 0

    /// The provider's stream ended and another follows it, a gap that no event reports.
    mutating func noteNewStream() {
        gaps += 1
    }

    /// The event as the engine is given it.
    mutating func telling(_ event: ProcessEvent) -> ProcessEvent {
        latest = nil
        switch event {
        case let .appeared(record): return .appeared(telling(record))
        case let .changed(record): return .changed(telling(record))
        case let .exited(record): return .exited(telling(record))
        case .gap:
            gaps += 1
            return event
        case .resynchronized, .firstPassEnded: return event
        }
    }

    private mutating func telling(_ record: ObservedProcess) -> ObservedProcess {
        let original = EngineProgram(path: record.executablePath, signing: record.signing)
        let before = ran[record.key] ?? []
        latest = (record.key, before.count)
        var telling = record
        if let run = before.last, run.original == original {
            telling.executablePath = run.told.path
            telling.signing = run.told.signing
            return telling
        }
        count += 1
        var run = Self.run(of: original, count)
        run.gapsBefore = gaps
        ran[record.key] = before + [run]
        telling.executablePath = run.told.path
        telling.signing = run.agent?.rule == .executablePath ? .unknown(.notReported) : run.told.signing
        return telling
    }

    private static func run(of program: EngineProgram, _ number: Int) -> Run {
        let bySignature: [EngineProgram: AgentKey] = [
            .agent: EngineRegistry.agent, .otherAgent: EngineRegistry.otherAgent, .bot: EngineRegistry.bot,
        ]
        if let agent = bySignature[program] {
            let path = ObservedString("/opt/example/runs/\(number)/agent")
            let told = SessionRootProgram(path: .known(path), signing: program.signing)
            return Run(original: program, told: told, agent: (agent, .codeSignature))
        }
        guard program == .pathAgent else {
            return Run(original: program, told: program.ofASession, agent: nil)
        }
        let signing = program.signing.map { signing in
            var own = signing
            own.signingIdentifier = ObservedString("path-agent-\(number)")
            return own
        }
        let told = SessionRootProgram(path: program.path, signing: signing)
        return Run(original: program, told: told, agent: (EngineRegistry.pathAgent, .executablePath))
    }
}

/// Holds every answer to what the processes ran, and to what was said of the session before.
struct RootProgramJudge {
    static let cases = [
        "a session's program", "a root that ran another program since", "a signature added later",
        "a signature that never came, its program replaced", "an answer after its session was dropped",
        "an answer about a session never kept",
    ]

    /// What was given for each session, a signature added since included, and which of its root's programs that is.
    private var given: [SessionRoot: (program: SessionRootProgram, index: Int)] = [:]
    private var kept: Set<SessionRoot> = []
    /// The sessions the engine keeps without a program.
    private var without: Set<SessionRoot> = []
    private var seen: [String: Set<SessionRoot>] = [:]

    /// What is wrong with what the engine says now, or `nil`.
    mutating func look(at engine: Engine, _ runs: ToldApart) -> String? {
        for (root, session) in engine.sessions {
            let isNew = kept.insert(root).inserted
            let problem = session.rootProgram.isKnown
                ? judge(session.rootProgram, of: root, runs)
                : judgeMissing(root, isNew: isNew, memoryDroppedSome: engine.memory.evictions > 0, runs)
            if let problem {
                return problem
            }
        }
        return lookAtAnswers(of: engine, runs)
    }

    /// What is wrong with a session the engine keeps without a program, or `nil`.
    ///
    /// Only a session found when its root ran something else already may be one: a small memory dropped what it knew of
    /// the process, and a walk of another one took it for a root before its own answer was worked out again.
    private mutating func judgeMissing(
        _ root: SessionRoot,
        isNew: Bool,
        memoryDroppedSome: Bool,
        _ runs: ToldApart
    ) -> String? {
        guard memoryDroppedSome else { return "a session has no program, though the memory dropped nothing" }
        if isNew {
            if Self.ranThen(root, runs).contains(where: { Self.isTheAgent($0.run, of: root) }) {
                return "a session has no program, though its root ran its agent when it was found"
            }
            without.insert(root)
            note("a session found when its root ran something else", root)
        }
        return without.contains(root) ? nil : "a session lost its program"
    }

    /// What is wrong with the answers the engine gives about processes, or `nil`.
    private mutating func lookAtAnswers(of engine: Engine, _ runs: ToldApart) -> String? {
        for (key, tracked) in engine.tracked {
            let program = engine.answer(for: key)?.rootProgram
            guard let root = tracked.answer.session else {
                if program != nil {
                    return "an answer of no session has a root's program"
                }
                continue
            }
            guard let program else { return "an answer that names a session says nothing of its program" }
            if let session = engine.sessions[root] {
                if session.rootProgram != program || tracked.rootProgram != program {
                    return "an answer gives another program than its session"
                }
                continue
            }
            let wasKept = kept.contains(root)
            note(wasKept ? "an answer after its session was dropped" : "an answer about a session never kept", root)
            guard program.isKnown else {
                note("an answer whose program is not known", root)
                continue
            }
            if let problem = judge(program, of: root, runs) {
                return problem
            }
        }
        return nil
    }

    /// What is wrong with a known program given for a session, or `nil`.
    private mutating func judge(_ program: SessionRootProgram, of root: SessionRoot, _ runs: ToldApart) -> String? {
        guard !without.contains(root) else { return "a session found without a program has one" }
        guard let before = given[root] else {
            let first = Self.ranThen(root, runs).first { ran in
                let isAllButItsSignature = program.path == ran.run.told.path && !program.signing.isKnown
                return (program == ran.run.told || isAllButItsSignature) && Self.isTheAgent(ran.run, of: root)
            }
            guard let first else { return "a program its root did not run then, or not as this agent" }
            given[root] = (program, first.index)
            return nil
        }
        if before.program == program {
            return nil
        }
        let ran = runs.ran[root.process] ?? []
        guard !before.program.signing.isKnown, let index = ran.lastIndex(where: { $0.told == program }) else {
            return "another program than was given before"
        }
        if index != before.index {
            // The stated limit: a file at the same path, run again across a gap that hid what came between.
            guard index > before.index, ran[index].gapsBefore > ran[before.index].gapsBefore else {
                return "the signature of another of its root's programs"
            }
            note("a signature from beyond a gap", root)
        }
        given[root] = (program, index)
        note("a signature added later", root)
        return nil
    }

    /// What a session's root process runs since the latest event, and what it ran until then, when that event only
    /// ended the moment before it: what the engine can have found it running just now.
    private static func ranThen(_ root: SessionRoot, _ runs: ToldApart) -> [(index: Int, run: ToldApart.Run)] {
        let ran = runs.ran[root.process] ?? []
        var last = [ran.count - 1]
        if let latest = runs.latest, latest.process == root.process, latest.ranBefore < ran.count {
            last.append(latest.ranBefore - 1)
        }
        return last.filter(ran.indices.contains).map { ($0, ran[$0]) }
    }

    /// Whether a program was the session's agent, known by the session's kind of rule.
    private static func isTheAgent(_ run: ToldApart.Run, of root: SessionRoot) -> Bool {
        run.agent?.key == root.agent && run.agent?.rule == root.rule
    }

    private mutating func note(_ name: String, _ root: SessionRoot) {
        seen[name, default: []].insert(root)
    }

    /// How many sessions reached each case, once the stream is over.
    func reached(_ runs: ToldApart) -> [String: Int] {
        var counts = seen.mapValues(\.count)
        counts["a session's program"] = given.count
        let left = given.filter { root, given in given.index < (runs.ran[root.process]?.count ?? 0) - 1 }
        counts["a root that ran another program since"] = left.count
        counts["a signature that never came, its program replaced"] = left.values
            .count { !$0.program.signing.isKnown }
        return counts
    }
}
