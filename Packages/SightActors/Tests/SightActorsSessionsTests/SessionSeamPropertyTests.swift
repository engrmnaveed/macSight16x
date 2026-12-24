// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The seam over the engine's seeded process streams, with their gaps and resyncs: two readers, one that keeps up and
/// one that reads now and then through a small buffer. Every reader's stream keeps the contract, holds what the engine
/// holds, passes on the provider's gaps, and says a session ended only when the engine ended it. A failure names the
/// seed that makes it; `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT` choose the streams, as for the engine's tests.
@Suite("Session seam on random streams")
struct SessionSeamPropertyTests {
    @Test func `every reader's stream keeps the contract and agrees with the engine`() async {
        var problems: [String] = []
        var reached: [String: Int] = [:]
        for history in SessionEnginePropertyTests.histories {
            await Task.yield()
            for (name, events, steps) in [
                ("given", history.events, true),
                ("without falling behind", history.world.events, false),
            ] {
                var run = SeamRun(history: history)
                for (index, event) in events.enumerated() {
                    run.apply(event, then: steps ? history.ownerSteps(after: index) : [])
                    if let problem = run.problems.first {
                        problems.append("seed \(history.seed), \(name), event \(index): \(problem)")
                        break
                    }
                }
                run.finish()
                if let problem = run.problems.first {
                    problems.append("seed \(history.seed), \(name), at the end: \(problem)")
                }
                for name in run.cases {
                    reached[name, default: 0] += 1
                }
            }
        }
        #expect(problems.isEmpty, "\(problems.prefix(5))")
        let enough = min(5, SessionEnginePropertyTests.histories.count / 20)
        for name in SeamRun.allCases {
            #expect(reached[name, default: 0] >= enough, "\(name): \(reached[name, default: 0])")
        }
        print("Seam streams reaching each case:", reached.sorted { $0.key < $1.key })
    }
}

/// What one step of the seam opened: each session comes before every one inside it. The stream does not show where a
/// step ends, since two can carry one time, so whoever drives the seam checks this, one call at a time. A gap or a
/// marker parts what one call gives into two steps.
private struct OpenedInStep {
    private var opened: Set<SessionRoot> = []
    private var namedAsBound: Set<SessionRoot> = []
    /// Whether the step opened a session and one inside it.
    private(set) var isNested = false

    /// Takes the step's next event, and tells whether it opens a session after one inside it.
    mutating func opensOuterLate(_ event: SessionEvent) -> Bool {
        switch event {
        case .gap, .resynchronized:
            self = OpenedInStep()
        case let .opened(session, _):
            isNested = isNested || !opened.isDisjoint(with: session.bounds)
            opened.insert(session.root)
            defer { namedAsBound.formUnion(session.bounds) }
            return namedAsBound.contains(session.root)
        case .changed, .ended, .notObserving:
            break
        }
        return false
    }
}

/// One process stream through the seam, with a reader that keeps up and a slow one, and what each must keep to.
struct SeamRun {
    static let fast: UInt64 = 0
    static let slow: UInt64 = 1
    static let allCases = [
        "a session opened", "a session changed", "a session ended", "a provider gap passed on",
        "the provider's resync reached the readers", "a reader fell behind", "a slow reader agreed after its resync",
        "a session ended inside a gap", "a resync voided by falling behind again", "a session opened already over",
        "the engine let go of a session before its end was reported", "the focus held agent processes",
        "observing stopped", "observing stopped inside a resync", "a second opening was read",
        "a provider gap ended a second opening", "a resync ended a second opening",
        "a slow reader agreed after a second opening", "a session and one inside it opened in one step",
    ]

    var seam: SessionSeam<AgentMatcher>
    var random: SeededGenerator
    let slowLimit: Int
    var fastAudit = SessionStreamAudit()
    var slowAudit = SessionStreamAudit()
    /// The gaps the fast reader was given, each with whether an end could not be reported at that step.
    var fastGaps: [(gap: ObservationGap, withEndNotReported: Bool)] = []
    var endsNotReported = 0
    /// The gaps every reader is owed, from the provider's streams alone.
    var owed = OwedGaps()
    /// Whether the slow reader has not been held to the fast one since a second opening was read.
    var slowOwesReopening = false
    /// What the fast reader held going on when a resync began, and the sessions the resync named.
    var fastHeldBeforeRun: Set<SessionRoot> = []
    var fastRunRoots: Set<SessionRoot> = []
    var problems: [String] = []
    var cases: Set<String> = []

    init(history: SessionStreamHistory, bufferLimit: Int = ProviderStream.bufferLimit) {
        seam = SessionSeam(engine: Engine.fixture(limits: history.limits, opened: false), bufferLimit: bufferLimit)
        random = SeededGenerator(state: history.seed &+ 11)
        slowLimit = 3 + random.below(10)
        seam.subscribe(Self.fast)
        seam.subscribe(Self.slow, limit: slowLimit)
    }

    mutating func apply(_ event: ProcessEvent, then steps: [SessionStreamHistory.OwnerStep]) {
        noteReopening(event)
        seam.apply(event)
        owed.take(event)
        drainFast()
        for step in steps {
            switch step {
            case .settle: seam.settle()
            case let .change(recognizer): seam.replaceRecognizer(recognizer)
            case .subscribeAgain:
                if seam.engine.run == .resync {
                    cases.insert("observing stopped inside a resync")
                }
                seam.beginOpening(after: SessionStreamHistory.endReason)
                owed.subscribeAgain()
            }
            drainFast()
        }
        readSlowly()
        if case .settle = steps.last {
            checkFocus()
        }
        // A resync is made when the reader asks, whole: it may pass a limit smaller than the sessions it restates.
        let room = max(slowLimit, seam.publisher.published.count + 2)
        if let pending = seam.buffer(of: Self.slow)?.pendingCount, pending > room {
            problems.append("the slow reader holds \(pending) events, over its limit of \(slowLimit)")
        }
    }

    /// Notes what the engine reads a second opening at: the first event after its marker.
    mutating func noteReopening(_ event: ProcessEvent) {
        guard seam.engine.reopeningWaits else { return }
        cases.insert("a second opening was read")
        slowOwesReopening = true
        if case let .gap(gap) = event {
            cases.insert(gap.reason.startsResync ? "a resync ended a second opening"
                : "a provider gap ended a second opening")
        }
    }

    /// The fast reader takes everything one call to the seam gave it, and is held to the engine.
    mutating func drainFast() {
        var last: [SessionRoot: AgentSession] = [:]
        var step = OpenedInStep()
        while let event = seam.next(for: Self.fast) {
            if step.opensOuterLate(event) {
                problems.append("a session opened after one inside it, in one step")
            }
            if step.isNested {
                cases.insert("a session and one inside it opened in one step")
            }
            if let session = event.session {
                last[session.root] = session
            }
            takeFast(event)
        }
        endsNotReported = seam.publisher.endsNotReported
        if let first = fastAudit.violations.first {
            problems.append("the fast reader's stream breaks \(first.rule) at \(first.index)")
        }
        // Inside a run of the provider the engine changes what the seam publishes only at its marker.
        guard !seam.isInRun else { return }
        for (root, session) in last where seam.engine.sessions[root].map({ $0 != session }) ?? false {
            if !session.life.isEnded {
                problems.append("a session event that is not the engine's record")
            }
        }
        let goingOn = seam.engine.sessions.filter { !$0.value.life.isEnded }
        if goingOn != fastAudit.goingOn {
            problems.append("the fast reader holds other sessions going on than the engine")
        }
        if seam.snapshot().observedThrough != seam.engine.table.latest {
            problems.append("the snapshot was observed to another moment than the engine's latest")
        }
    }

    /// One event the fast reader takes: audited, and, at a resync's marker, what the resync left out held to the
    /// engine, which must have ended it.
    mutating func takeFast(_ event: SessionEvent) {
        if case let .gap(gap) = event, gap.reason.startsResync {
            if !fastAudit.isInsideRun {
                fastHeldBeforeRun = Set(fastAudit.goingOn.keys)
            }
            fastRunRoots = []
        }
        let wasInRun = fastAudit.isInsideRun
        fastAudit.check(event)
        note(event)
        if let session = event.session {
            fastRunRoots.insert(session.root)
        }
        if case let .gap(gap) = event {
            fastGaps.append((gap, seam.publisher.endsNotReported > endsNotReported))
        }
        guard event == .resynchronized, wasInRun else { return }
        for root in fastHeldBeforeRun.subtracting(fastRunRoots) {
            cases.insert("a session ended inside a gap")
            if let kept = seam.engine.sessions[root], !kept.life.isEnded {
                problems.append("a resync left out a session the engine has going on")
            }
        }
        fastHeldBeforeRun = []
    }

    /// The slow reader takes everything now and then, some events at other times, and nothing most of the time.
    mutating func readSlowly() {
        let roll = random.below(100)
        guard roll < 45 else { return }
        let count = roll < 25 ? Int.max : 1 + random.below(4)
        var taken = 0
        let behind = seam.buffer(of: Self.slow)?.isBehind ?? false
        if behind {
            cases.insert("a reader fell behind")
        }
        while taken < count, let event = seam.next(for: Self.slow) {
            if case let .gap(gap) = event, gap.reason.startsResync, slowAudit.isInsideRun, taken > 0 || !behind {
                cases.insert("a resync voided by falling behind again")
            }
            slowAudit.check(event)
            taken += 1
        }
        if let first = slowAudit.violations.first {
            problems.append("the slow reader's stream breaks \(first.rule) at \(first.index)")
        }
        let drained = seam.buffer(of: Self.slow).map { !$0.hasNext } ?? true
        guard drained, !slowAudit.isInsideRun, !fastAudit.isInsideRun else { return }
        if slowAudit.goingOn != fastAudit.goingOn {
            problems.append("the slow reader, drained, holds other sessions going on than the fast one")
            return
        }
        if behind {
            cases.insert("a slow reader agreed after its resync")
        }
        if slowOwesReopening, !seam.isInRun {
            slowOwesReopening = false
            cases.insert("a slow reader agreed after a second opening")
        }
    }

    mutating func note(_ event: SessionEvent) {
        switch event {
        case let .opened(session, _):
            let over = session.life.isEnded && !fastAudit.isInsideRun
            cases.insert(over ? "a session opened already over" : "a session opened")
        case .changed: cases.insert("a session changed")
        case .ended: cases.insert("a session ended")
        case let .gap(gap) where gap.reason.startsResync: cases.insert("the provider's resync reached the readers")
        case .gap: cases.insert("a provider gap passed on")
        case .notObserving: cases.insert("observing stopped")
        case .resynchronized: break
        }
    }

    /// Once everything is resolved, the focus the seam keeps as processes come and go is what a look at every running
    /// process gives: each whose answer names a session going on, and that is its root or runs its agent.
    mutating func checkFocus() {
        guard !seam.isInRun else { return }
        let engine = seam.engine
        let plain = Set(engine.table.processes.filter { $0.exit == nil }.compactMap { record -> ProcessKey? in
            guard let root = engine.answer(for: record.key)?.attribution.session,
                  let session = engine.sessions[root], !session.life.isEnded
            else { return nil }
            let runs = SessionMember.Role(match: engine.recognizer.sessionRoot(record), in: root) == .runsTheAgent
            return record.key == root.process || runs ? record.key : nil
        })
        let focus = seam.attention.focus
        if plain != focus {
            let missing = plain.subtracting(focus).count
            let extra = focus.subtracting(plain).count
            problems.append("the focus is not the agent processes going on: \(missing) missing, \(extra) more")
        } else if !plain.isEmpty {
            cases.insert("the focus held agent processes")
        }
    }

    /// At the end: every run ended, nothing settled too early, and every gap a reader is owed given to it in order.
    mutating func finish() {
        seam.settle()
        drainFast()
        checkFocus()
        if let breach = fastAudit.finish() {
            problems.append("the fast reader's stream ends inside a run (\(breach.rule))")
        }
        if seam.engine.eventsAfterSettle > 0 {
            problems.append("events came at a moment already settled")
        }
        if seam.publisher.endsNotReported > 0 {
            cases.insert("the engine let go of a session before its end was reported")
        }
        var remaining = owed.gaps[...]
        for (gap, withEndNotReported) in fastGaps
            where remaining.first?.isMet(by: gap, withEndNotReported: withEndNotReported) ?? false
        {
            remaining = remaining.dropFirst()
        }
        if !remaining.isEmpty {
            problems.append("a gap owed did not reach the reader: \(remaining.count) of \(owed.gaps.count)")
        }
    }
}
