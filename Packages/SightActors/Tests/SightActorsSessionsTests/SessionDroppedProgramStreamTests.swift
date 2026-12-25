// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The program of a session for good, over made-up streams in which sessions are soon dropped and what the engine
/// recognizes changes, so that one agent is known by another signature than before (`DroppedSessionHistory`).
///
/// A failure names the seed that makes it: `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT` choose the streams, as for
/// `SessionEnginePropertyTests`.
@Suite("Session engine: the program of a session it no longer keeps, on random streams")
struct SessionDroppedProgramStreamTests {
    /// Enough to catch an engine that works the program out again: it breaks the rule in about 19 of 1,000 streams.
    static let defaultCount = 300

    static let histories: [DroppedSessionHistory] = {
        let environment = ProcessInfo.processInfo.environment
        let first = environment["SIGHT_FUZZ_SEED"].flatMap { UInt64($0) } ?? 0
        let count = environment["SIGHT_FUZZ_COUNT"].flatMap { Int($0) } ?? defaultCount
        return (first ..< first + UInt64(count)).map { DroppedSessionHistory(seed: $0) }
    }()

    @Test func `every generated stream keeps the contract`() {
        let broken = Self.histories.compactMap { history -> String? in
            ProcessStreamAudit.violations(
                in: history.steps.compactMap(\.event), capabilities: .demo, personUserID: 501, finished: true
            ).first.map { "seed \(history.seed): \($0.rule) at \($0.index)" }
        }
        #expect(broken.isEmpty, "\(broken.prefix(5))")
    }

    @Test func `no session is ever given two programs, whatever is dropped or changed`() async {
        var problems: [String] = []
        var reached: [String: Int] = [:]
        for history in Self.histories {
            await Task.yield()
            var engine = ToldEngine.fixture(history.first, limits: history.limits, opened: false)
            var judge = OneProgramJudge(recognizer: history.first)
            for (index, step) in history.steps.enumerated() {
                switch step {
                case let .event(event):
                    judge.note(event)
                    engine.apply(event)
                case let .change(recognizer):
                    judge.recognizers.append(recognizer)
                    engine.replaceRecognizer(recognizer)
                case .settle:
                    engine.settle()
                }
                if let problem = judge.look(at: engine) {
                    problems.append("seed \(history.seed), step \(index): \(problem)")
                    break
                }
            }
            engine.settle()
            if engine.droppedPrograms.keys.contains(where: { engine.table.process($0) == nil }) {
                problems.append("seed \(history.seed): a program is kept longer than its root's record")
            }
            reached.merge(judge.reached.mapValues(\.count), uniquingKeysWith: +)
        }
        #expect(problems.isEmpty, "\(problems.count) of \(Self.histories.count): \(problems.prefix(5))")
        // Each case is reached by some sessions (the counts are printed for the record).
        for name in OneProgramJudge.cases {
            #expect(reached[name, default: 0] >= Self.histories.count / 10, "\(name): \(reached[name, default: 0])")
        }
        print(
            "Sessions reaching each case of a program kept for good, over \(Self.histories.count) streams:",
            reached.sorted { $0.key < $1.key }
        )
    }
}

/// Holds everything the engine says of a session's program to one rule: one known program for good, which its root was
/// reported with and which something the engine recognized by took for that session; a signature that was missing may
/// be added to it, once.
///
/// It does not ask what the engine keeps or how. `RootProgramJudge` tells every run of a program apart, and says which
/// one it must be; this one holds where the recognizer changes.
struct OneProgramJudge {
    static let cases = [
        "a session's program", "a late answer about a dropped session",
        "a late answer about a dropped session whose root ran on", "a program not known",
        "a session never kept",
    ]

    var recognizers: [ToldRecognizer]
    private(set) var reached: [String: Set<SessionRoot>] = [:]
    private var given: [SessionRoot: SessionRootProgram] = [:]
    /// The sessions the engine kept with no program, which have none for good.
    private var without: Set<SessionRoot> = []
    private var kept: Set<SessionRoot> = []
    /// The processes with an answer that names a session, by that session, while it was kept.
    private var named: [ProcessKey: SessionRoot] = [:]
    private var records: [ProcessKey: [ObservedProcess]] = [:]

    init(recognizer: ToldRecognizer) {
        recognizers = [recognizer]
    }

    mutating func note(_ event: ProcessEvent) {
        switch event {
        case let .appeared(record), let .changed(record), let .exited(record):
            records[record.key, default: []].append(record)
        case .gap, .resynchronized, .firstPassEnded:
            break
        }
    }

    /// What is wrong with what the engine says now, or `nil`.
    mutating func look(at engine: ToldEngine) -> String? {
        for (root, session) in engine.sessions {
            if kept.insert(root).inserted, !session.rootProgram.isKnown {
                without.insert(root)
            }
            if let problem = judge(session.rootProgram, of: root) {
                return "a kept session: \(problem)"
            }
        }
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
                named[key] = root
                if session.rootProgram != program {
                    return "an answer gives another program than its session"
                }
            } else {
                noteNotKept(root, by: key)
            }
            if let problem = judge(program, of: root) {
                return "an answer: \(problem)"
            }
        }
        return nil
    }

    private mutating func noteNotKept(_ root: SessionRoot, by key: ProcessKey) {
        guard kept.contains(root) else {
            reached["a session never kept", default: []].insert(root)
            return
        }
        guard named[key] != root else { return }
        reached["a late answer about a dropped session", default: []].insert(root)
        if let first = given[root], let last = records[root.process]?.last, SessionRootProgram(of: last) != first {
            reached["a late answer about a dropped session whose root ran on", default: []].insert(root)
        }
    }

    /// What is wrong with a program given for a session, or `nil`.
    private mutating func judge(_ program: SessionRootProgram, of root: SessionRoot) -> String? {
        guard program.isKnown else {
            reached["a program not known", default: []].insert(root)
            return nil
        }
        guard !without.contains(root) else { return "a session kept without a program has one" }
        guard let before = given[root] else {
            guard fits(program, root) else { return "a program its root did not run as this agent" }
            given[root] = program
            reached["a session's program", default: []].insert(root)
            return nil
        }
        guard before != program else { return nil }
        guard !before.signing.isKnown, before.path == program.path else { return "a second program" }
        guard records[root.process]?.contains(where: { SessionRootProgram(of: $0) == program }) == true else {
            return "a signature its root was never reported with"
        }
        given[root] = program
        return nil
    }

    /// Whether the root was reported with this program, and one of the recognizers so far took it for the session.
    private func fits(_ program: SessionRootProgram, _ root: SessionRoot) -> Bool {
        (records[root.process] ?? []).contains { record in
            SessionRootProgram(of: record) == program && recognizers.contains { recognizer in
                recognizer.sessionRoot(record).map { $0.agent == root.agent && $0.rule == root.rule } ?? false
            }
        }
    }
}
