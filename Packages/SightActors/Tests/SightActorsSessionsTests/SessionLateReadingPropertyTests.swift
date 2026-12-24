// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What must hold while signatures are read late, over the seeded streams of `LateReadingHistory`, with the usual
/// limits and with small ones: which answers may still change, what a reader is told meanwhile, and that what the
/// engine notes for it agrees with its answers.
@Suite("Session engine: what holds while programs are read late, on random streams")
struct SessionLateReadingPropertyTests {
    /// Every answer that says it is final keeps its session and that session's program until there is news of the
    /// process itself, or a new registry file. Its chain may lose its completeness, and nothing else.
    ///
    /// With a memory that lets go of nothing, as it does with the room it has by default (`SessionEngineRoomTests`):
    /// what it let go of, no answer can rest on.
    @Test(arguments: [false, true], [false, true])
    func `a final answer changes only by news of the process itself`(hasSmallLimits: Bool, readsNewFile: Bool) async {
        var problems: [String] = []
        var finals = FinalAnswers()
        for seed in SessionLateReadingStreamTests.seeds {
            await Task.yield()
            let history = LateReadingHistory(seed: seed, hasSmallLimits: hasSmallLimits)
            let newFileAt = readsNewFile ? history.newFileAt : nil
            var limits = history.limits
            limits.memoryCapacity = nil
            finals.begin(limits, EngineRegistry.matcher(other: !readsNewFile))
            for (index, step) in history.steps.enumerated() {
                if let problem = finals.take(step.event) {
                    problems.append("seed \(seed), step \(index): \(problem)")
                    break
                }
                if index == newFileAt {
                    finals.readNewFile()
                }
            }
        }
        #expect(problems.isEmpty, "\(problems.count): \(problems.prefix(5))")
        print("Final answers held:", finals.held, "; answers still open that changed:", finals.openChanged)
        // Otherwise the streams would show nothing: some answers are held, and some of those still open do change.
        #expect(finals.held > 100 * SessionLateReadingStreamTests.seeds.count)
        #expect(finals.openChanged > SessionLateReadingStreamTests.seeds.count / 2)
    }

    /// Between two settles, an answer is given only if the moment under way will leave it as it is. Over half the
    /// streams asked for, since it settles a copy after each event.
    @Test(arguments: [false, true])
    func `what the seam answers in the middle of a moment is what it answers once the moment is over`(
        hasSmallLimits: Bool
    ) async {
        var problems: [String] = []
        var answered = 0
        var heldBack = 0
        let seeds = SessionLateReadingStreamTests.seeds
        for seed in seeds.prefix((seeds.count + 1) / 2) {
            await Task.yield()
            let history = LateReadingHistory(seed: seed, hasSmallLimits: hasSmallLimits)
            var seam = SessionSeam(engine: Engine.fixture(limits: history.limits, opened: false))
            for (index, step) in history.steps.enumerated() {
                guard let event = step.event else {
                    seam.settle()
                    continue
                }
                seam.apply(event)
                guard !seam.isInRun else { continue }
                var over = seam
                over.settle()
                for record in over.engine.table.processes {
                    guard case let .answered(now) = seam.attribution(of: record.key) else {
                        heldBack += 1
                        continue
                    }
                    answered += 1
                    let then = over.engine.answer(for: record.key)
                    if now.attribution.session != then?.attribution.session || now.rootProgram != then?.rootProgram {
                        problems.append("seed \(seed), step \(index), pid \(record.key.pid)")
                    }
                }
            }
        }
        #expect(problems.isEmpty, "\(problems.count): \(problems.prefix(5))")
        print("Answers given in the middle of a moment:", answered, "; held back:", heldBack)
        #expect(answered > 0 && heldBack > 0)
    }

    /// A correction reaches a reader as any other change does: by the contract, and with nothing left untold.
    @Test(arguments: [false, true])
    func `a reader is told of every correction, and by the contract`(hasSmallLimits: Bool) async {
        var problems: [String] = []
        var corrected = 0
        for seed in SessionLateReadingStreamTests.seeds {
            await Task.yield()
            let history = LateReadingHistory(seed: seed, hasSmallLimits: hasSmallLimits)
            var seam = SessionSeam(engine: Engine.fixture(limits: history.limits, opened: false))
            seam.subscribe(1)
            var reader = AuditedReader()
            for (index, step) in history.steps.enumerated() {
                if let event = step.event {
                    seam.apply(event)
                } else {
                    seam.settle()
                }
                while let event = seam.next(for: 1) {
                    corrected += reader.take(event) ? 1 : 0
                }
                if let problem = reader.problem(beside: seam) {
                    problems.append("seed \(seed), step \(index): \(problem)")
                    break
                }
            }
        }
        #expect(problems.isEmpty, "\(problems.count): \(problems.prefix(5))")
        // Of all that a reader is told, only a correction counts fewer that joined.
        #expect(corrected > SessionLateReadingStreamTests.seeds.count / 10, "\(corrected)")
    }

    @Test(arguments: [false, true], [false, true])
    func `what the engine notes of late readings agrees with its answers`(
        hasSmallLimits: Bool, readsNewFile: Bool
    ) async {
        var problems: [String] = []
        var noted = 0
        for seed in SessionLateReadingStreamTests.seeds {
            await Task.yield()
            let history = LateReadingHistory(seed: seed, hasSmallLimits: hasSmallLimits)
            let newFileAt = readsNewFile ? history.newFileAt : nil
            let registry = EngineRegistry.matcher(other: !readsNewFile)
            var engine = Engine.fixture(registry: registry, limits: history.limits, opened: false)
            for (index, step) in history.steps.enumerated() {
                if let event = step.event {
                    engine.apply(event)
                    continue
                }
                if index == newFileAt {
                    engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
                }
                engine.settle()
                noted += engine.restingOn.count
                if let problem = engine.problemInNotes ?? engine.problemInMembers {
                    problems.append("seed \(seed), step \(index): \(problem)")
                    break
                }
            }
        }
        #expect(problems.isEmpty, "\(problems.count): \(problems.prefix(5))")
        #expect(noted > SessionLateReadingStreamTests.seeds.count)
    }
}

/// What a reader of sessions was told, by the contract's audit.
private struct AuditedReader {
    private var audit = SessionStreamAudit()
    private var sessions: [SessionRoot: AgentSession] = [:]

    /// Takes an event, and gives whether it says that fewer joined a session than an earlier one did.
    mutating func take(_ event: SessionEvent) -> Bool {
        audit.check(event)
        switch event {
        case let .opened(session, _), let .changed(session, _), let .ended(session, _):
            let before = sessions.updateValue(session, forKey: session.root)
            return before.map { session.counts.joined < $0.counts.joined } ?? false
        case .gap, .resynchronized, .notObserving:
            return false
        }
    }

    /// A rule the stream broke, or a session going on that the reader holds as another than the engine does, if any.
    func problem(beside seam: SessionSeam<AgentMatcher>) -> String? {
        if let first = audit.violations.first {
            return "\(first.rule)"
        }
        guard !seam.isInRun, seam.engine.news.isEmpty else { return nil }
        return seam.engine.sessions.first { !$0.value.life.isEnded && sessions[$0.key] != $0.value }
            .map { "the session of pid \($0.key.process.pid) is not as the reader was told" }
    }
}

/// The answers an engine gave as final, held to what it answers later.
private struct FinalAnswers {
    private var engine = Engine.fixture(opened: false)
    /// The latest answer of each process, and its record then.
    private var answers: [ProcessKey: (answer: ProcessAnswer, record: ObservedProcess)] = [:]
    /// The processes reported outside a run since the last settle.
    private var reported: Set<ProcessKey> = []
    /// How often an answer given as final was asked again, and how often one that was not final changed by the reading
    /// of another program.
    private(set) var held = 0
    private(set) var openChanged = 0

    mutating func begin(_ limits: SessionEngineLimits, _ registry: AgentMatcher) {
        engine = Engine.fixture(registry: registry, limits: limits, opened: false)
        answers = [:]
        reported = []
    }

    /// Has the engine go on under a file that knows the other agent, which may change any answer.
    mutating func readNewFile() {
        engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        engine.settle()
        answers = [:]
    }

    /// Takes an event, or a settle, after which it compares.
    mutating func take(_ event: ProcessEvent?) -> String? {
        if let event {
            engine.apply(event)
            if !engine.isInRun, let key = event.record?.key {
                reported.insert(key)
            }
            return nil
        }
        engine.settle()
        guard !engine.isInRun else { return nil }
        defer { reported = [] }
        var latest: [ProcessKey: (answer: ProcessAnswer, record: ObservedProcess)] = [:]
        for record in engine.table.processes {
            guard let answer = engine.answer(for: record.key) else { continue }
            latest[record.key] = (answer, record)
            guard let before = answers[record.key], !reported.contains(record.key),
                  !Engine.changedSince(before.record, record) else { continue }
            let isSame = before.answer.attribution.session == answer.attribution.session
                && before.answer.rootProgram == answer.rootProgram
            if before.answer.awaitsSignature {
                openChanged += isSame ? 0 : 1
                continue
            }
            held += 1
            if !isSame {
                return "the final answer of pid \(record.key.pid) names another session or program"
            }
            if answer.awaitsSignature || !before.answer.chainStays(in: answer) {
                return "the final answer of pid \(record.key.pid) is \(answer.awaitsSignature ? "open" : "in others")"
            }
        }
        answers = latest
        return nil
    }
}

private extension ProcessAnswer {
    /// Whether a later answer lists the same sessions around its own, and claims no more of them than this one.
    func chainStays(in later: ProcessAnswer) -> Bool {
        guard let mine = attribution.enclosing, let theirs = later.attribution.enclosing else {
            return attribution.enclosing == later.attribution.enclosing
        }
        return mine.sessions == theirs.sessions && mine.leftOut == theirs.leftOut
            && (mine.isComplete || !theirs.isComplete)
    }
}

private extension SessionEngine {
    /// A note that disagrees with another or with what is above its process, if any.
    var problemInNotes: String? {
        for (above, resting) in restingOn {
            guard let one = notes[above], one.isToCome || one.restsOn != nil, !resting.isEmpty else {
                return "something rests on pid \(above.pid), which decides nothing"
            }
            for key in resting {
                guard let own = notes[key], own.restsOn == above || own.asks == above else {
                    return "pid \(key.pid) is listed under pid \(above.pid) and does not say so"
                }
            }
        }
        for (key, own) in notes {
            guard tracked[key] != nil, !own.saysNothing else {
                return "the notes of pid \(key.pid) say nothing, or are of a process let go of"
            }
            for above in [own.restsOn, own.asks].compactMap(\.self) {
                guard restingOn[above]?.contains(key) == true, Self.startsFirst(above, key) else {
                    return "pid \(key.pid) rests on pid \(above.pid), which does not list it or started later"
                }
            }
        }
        for (key, held) in tracked {
            if notes[key]?.isToCome ?? false != (table.process(key).map(Self.isStillToRead) ?? false) {
                return "pid \(key.pid) is noted wrongly as read or not"
            }
            if held.isRemembered, notes[key]?.asks != nil {
                return "pid \(key.pid) asks the process responsible for an answer the memory keeps"
            }
            if memory.session(of: key) != nil, !held.isKept || notes[key].map({ $0.rememberedIn == nil }) ?? false {
                return "the memory keeps a session for pid \(key.pid), and that or since when is not noted"
            }
        }
        return answeredAgain.allSatisfy { tracked[$0] != nil } ? nil : "a process let go of is still to be told"
    }

    /// A session whose members are not those whose answers name it, if any.
    var problemInMembers: String? {
        var running: [SessionRoot: Set<ProcessKey>] = [:]
        var members: [SessionRoot: Int] = [:]
        for (key, held) in tracked {
            guard let member = held.member else { continue }
            members[member, default: 0] += 1
            if held.answer.session != member {
                return "pid \(key.pid) is a member of a session its answer does not name"
            }
            if table.isRunning(key) {
                running[member, default: []].insert(key)
            }
        }
        for (root, session) in sessions {
            let found = running[root] ?? []
            if membership[root]?.running ?? [] != found || session.counts.membersRunning != found.count {
                return "the session of pid \(root.process.pid) counts other running members than there are"
            }
            if session.counts.joined < members[root] ?? 0 {
                return "the session of pid \(root.process.pid) counts fewer that joined than are in it"
            }
        }
        return nil
    }
}
