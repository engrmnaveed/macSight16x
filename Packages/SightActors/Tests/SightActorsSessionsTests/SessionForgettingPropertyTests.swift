// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// Forgetting everything, on the engine's seeded process streams: a seam that took part of a stream, forgot it and was
/// given the opening of a new one says, event by event, what a seam made at that moment says. A failure names the seed
/// that makes it; `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT` choose the streams, as for the engine's tests.
@Suite("Session seam that forgot everything, on random streams", .hangCeiling)
struct SessionForgettingPropertyTests {
    @Test func `a seam that forgot everything is the seam a start at that moment makes`() async {
        var problems: [String] = []
        var reached: [String: Int] = [:]
        for history in SessionEnginePropertyTests.histories {
            await Task.yield()
            var run = ForgettingRun(history)
            run.run()
            if let problem = run.problem {
                problems.append("seed \(history.seed): \(problem)")
            }
            for name in run.cases {
                reached[name, default: 0] += 1
            }
        }
        #expect(problems.isEmpty, "\(problems.prefix(5))")
        let enough = min(5, SessionEnginePropertyTests.histories.count / 20)
        for name in ForgettingRun.allCases {
            #expect(reached[name, default: 0] >= enough, "\(name): \(reached[name, default: 0])")
        }
        print("Streams forgotten, reaching each case:", reached.sorted { $0.key < $1.key })
    }
}

/// One seeded stream, forgotten somewhere in it, and the seam started there.
private struct ForgettingRun {
    static let allCases = [
        "sessions going on were forgotten", "ended sessions were forgotten", "a dropped session's count was forgotten",
        "gaps were forgotten", "a reader that was behind was forgotten", "forgotten inside a run",
        "forgotten while nothing was observed", "forgotten inside a moment", "a screen was watching",
        "a session was found again", "the file changed after it", "a reader fell behind after it",
    ]
    private static let reader: UInt64 = 7
    /// After every process of the first stream has started, so that a chain found again may be incomplete.
    private static let began = EngineWorld.began.addingTimeInterval(1.2)

    let history: SessionStreamHistory
    private var random: SeededGenerator
    private var seam: SessionSeam<AgentMatcher>
    private(set) var problem: String?
    private(set) var cases: Set<String> = []

    init(_ history: SessionStreamHistory) {
        self.history = history
        random = SeededGenerator(state: history.seed &+ 23)
        seam = SessionSeam(engine: Engine.fixture(limits: history.limits, opened: false), bufferLimit: 6)
    }

    mutating func run() {
        // Somewhere in what the subscriber was given, so inside openings, resyncs and moments too.
        let given = random.below(history.events.count)
        seam.isWatched = random.chance(50)
        seam.subscribe(0)
        for index in 0 ... given {
            apply(history.events[index], then: history.ownerSteps(after: index), to: &seam)
        }
        note()

        let held = seam.engine.sessions.keys
        let known = history.events[...given].processes
        let (changes, isWatched) = (seam.snapshot().changeCount, seam.isWatched)
        let file = EngineRegistry.matcher(sequence: 90, other: random.chance(50))
        let named = (seam.engine.projectIDs as? CountingProjectIDs)?.count ?? 0
        seam.startOver(with: file, at: Self.began)
        guard SeamSays(seam, of: known).isNothing, seam.isInRun, seam.readerCount == 0 else {
            problem = "it holds something of what it forgot"
            return
        }
        guard seam.snapshot().changeCount > changes else {
            problem = "its snapshot counts as one already seen"
            return
        }

        var fresh = SessionSeam(
            engine: Engine(
                recognizer: file,
                began: Self.began,
                home: ProjectFixture.rule,
                startsAreExact: true,
                projectIDs: CountingProjectIDs(count: named),
                limits: history.limits
            ),
            bufferLimit: 6
        )
        fresh.isWatched = isWatched
        let upTo = history.liveIndex.filter { $0.key <= given }.values.max() ?? 0
        compare(with: &fresh, from: upTo + 1, known: known)
        if !held.filter({ seam.engine.sessions[$0] != nil }).isEmpty {
            cases.insert("a session was found again")
        }
    }

    /// Gives both the opening of the world as it stands at an event of it, then the rest of the world.
    private mutating func compare(
        with fresh: inout SessionSeam<AgentMatcher>, from first: Int, known: Set<ProcessKey>
    ) {
        let world = history.world.events
        let opening = world[..<first].openingAfter()
        let processes = known.union(world.processes)
        var steps: [Int: [SessionStreamHistory.OwnerStep]] = [:]
        for (index, live) in history.liveIndex where live >= first {
            steps[live] = history.ownerSteps(after: index)
        }
        seam.subscribe(Self.reader)
        fresh.subscribe(Self.reader)
        // The marker of the world's own opening is no event of a stream that has had one.
        let rest = world.indices.dropFirst(first).filter { world[$0] != .resynchronized }
        let events = opening.map { ($0, []) } + rest.map { (world[$0], steps[$0] ?? []) }
        for (count, (event, steps)) in events.enumerated() {
            apply(event, then: steps, to: &seam)
            apply(event, then: steps, to: &fresh)
            for case .change in steps {
                cases.insert("the file changed after it")
            }
            let isLast = count == events.count - 1
            let asked = isLast || count.isMultiple(of: 8) ? processes : []
            guard SeamSays(seam, of: asked) == SeamSays(fresh, of: asked) else {
                problem = "it says another thing than a new one at event \(count) after it"
                return
            }
            guard isLast || random.chance(20) else { continue }
            if seam.buffer(of: Self.reader)?.isBehind == true {
                cases.insert("a reader fell behind after it")
            }
            guard read(&seam) == read(&fresh) else {
                problem = "its reader is given another stream at event \(count) after it"
                return
            }
        }
    }

    private func read(_ seam: inout SessionSeam<AgentMatcher>) -> [SessionEvent] {
        var events: [SessionEvent] = []
        while let event = seam.next(for: Self.reader) {
            events.append(event)
        }
        return events
    }

    private func apply(
        _ event: ProcessEvent, then steps: [SessionStreamHistory.OwnerStep], to seam: inout SessionSeam<AgentMatcher>
    ) {
        seam.apply(event)
        for step in steps {
            switch step {
            case .settle: seam.settle()
            case let .change(recognizer): seam.replaceRecognizer(recognizer)
            case .subscribeAgain: seam.beginOpening(after: SessionStreamHistory.endReason)
            }
        }
    }

    /// Notes what there is to forget.
    private mutating func note() {
        let snapshot = seam.snapshot()
        let ended = snapshot.sessions.count(where: \.life.isEnded)
        let there = [
            "sessions going on were forgotten": ended < snapshot.sessions.count,
            "ended sessions were forgotten": ended > 0,
            "a dropped session's count was forgotten": snapshot.counts.endedSessionsDropped > 0,
            "gaps were forgotten": snapshot.sessions.contains { $0.gaps.latest != nil },
            "a reader that was behind was forgotten": seam.buffer(of: 0)?.isBehind == true,
            "forgotten inside a run": seam.isInRun,
            "forgotten while nothing was observed": snapshot.notObservedSince != nil,
            "forgotten inside a moment": seam.attributionsWaiting,
            "a screen was watching": seam.isWatched,
        ]
        cases.formUnion(there.filter(\.value).keys)
    }
}

private extension SessionSeam {
    /// Whether a process that runs has no answer yet for what was last told of it.
    var attributionsWaiting: Bool {
        !isInRun && engine.table.processes.contains { attribution(of: $0.key) == .notYetResolved }
    }
}
