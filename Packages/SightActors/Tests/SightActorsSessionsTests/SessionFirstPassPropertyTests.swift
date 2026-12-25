// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The engine's seeded process streams, told somewhere that the first pass over the signatures is over. A failure names
/// the seed that makes it; `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT` choose the streams, as for the engine's tests.
@Suite("Session seam told that the first pass is over, on random streams", .hangCeiling)
struct SessionFirstPassPropertyTests {
    /// Over the engine's streams, and over others in which four programs in ten are read late.
    @Test(arguments: [false, true])
    func `it changes nothing but what the snapshot says of it, once its moment is settled`(areReadLate: Bool) async {
        let histories = areReadLate ? SessionEnginePropertyTests.lateHistories : SessionEnginePropertyTests.histories
        var problems: [String] = []
        var reached: [String: Int] = [:]
        for history in histories {
            await Task.yield()
            var run = FirstPassRun(history)
            run.run()
            if let problem = run.problem {
                problems.append("seed \(history.seed): \(problem)")
            }
            for name in run.cases {
                reached[name, default: 0] += 1
            }
        }
        #expect(problems.isEmpty, "\(problems.prefix(5))")
        let enough = min(3, histories.count / 30)
        for name in FirstPassRun.allCases {
            #expect(reached[name, default: 0] >= enough, "\(name): \(reached[name, default: 0])")
        }
        print("Streams told of the first pass, reaching each case:", reached.sorted { $0.key < $1.key })
    }
}

/// One seeded stream given to two seams, one of them also told that the first pass is over: at the end of some moment
/// or right after a run, and again after every resync that follows, as the contract has it.
private struct FirstPassRun {
    static let allCases = [
        "told at a moment's end", "told right after the opening", "told right after a resync",
        "told again after a resync", "told right after a second opening", "the source failed before it was settled",
        "a quiet stream settled it", "the next moment settled it", "a gap settled it", "an agent was known with it",
        "a change of file took it back", "a change inside a resync took it back",
        "a change waited for the end of the next moment", "a change that settled showed an agent",
    ]
    private static let reader: UInt64 = 0

    /// What a change of file that has not settled waits for.
    private enum Wait {
        /// The marker that ends the run it came in.
        case theRun
        /// What settles the moment it came in.
        case thisMoment
        /// What settles the moment after the one it came at the end of, which was settled by then; or, if they come
        /// first, a gap or a quiet stream.
        case theNextMoment
    }

    let history: SessionStreamHistory
    private let secondOpenings: Set<Int>
    private var random: SeededGenerator
    private var told: SessionSeam<AgentMatcher>
    /// The seam that is not told, until the stream first ends: with a provider of exact times a second opening is read
    /// at the first event after it, so from there on the two differ in when that was.
    private var untold: SessionSeam<AgentMatcher>?
    /// The latest moment the streams have given.
    private var latest: Date?
    /// The moment this stream first told it at.
    private var toldAt: Date?
    /// Whether that moment is settled.
    private var isOver = false
    /// The change of file that has not settled, if there is one.
    private var change: Wait?
    private var changesInRuns = 0
    /// The moment under way, outside a run, and whether it is settled already.
    private var underWay: (moment: Date?, isSettled: Bool) = (nil, false)
    /// What the snapshot said last, and how often that changed.
    private var said = (isOver: false, changes: 0)
    /// The sessions going on that settling the moment gives. None inside a run, which a settle does not end.
    private var due: Set<SessionRoot> = []
    private(set) var problem: String?
    private(set) var cases: Set<String> = []

    init(_ history: SessionStreamHistory) {
        self.history = history
        secondOpenings = history.secondOpeningMarkers
        random = SeededGenerator(state: history.seed &+ 41)
        told = SessionSeam(engine: Engine.fixture(limits: history.limits, opened: false))
        told.subscribe(Self.reader)
        untold = told
    }

    mutating func run() {
        for index in history.events.indices {
            take(history.events[index])
            if let moment = momentToTell(after: index) {
                let wasInRun = told.isInRun
                told.apply(.firstPassEnded(moment))
                follow(.firstPassEnded(moment), wasInRun: wasInRun)
                toldAt = toldAt ?? moment
                check(settledBy: nil)
            }
            for step in history.ownerSteps(after: index) {
                take(step)
            }
            // The engine's streams have no change of file inside a resync.
            if told.isInRun, isOver, random.chance(5) {
                changesInRuns += 1
                take(.change(EngineRegistry.matcher(
                    sequence: 100 + changesInRuns, other: changesInRuns.isMultiple(of: 2)
                )))
            }
            if let problem {
                self.problem = "\(problem), at event \(index)"
                return
            }
        }
    }

    private mutating func take(_ event: ProcessEvent) {
        let moment = SessionStreamHistory.moment(of: event)
        // Outside a run, a gap and an event of another moment settle the one under way.
        let wasInRun = told.isInRun
        let settles = !wasInRun && moment != toldAt
        told.apply(event)
        untold?.apply(event)
        if case let .gap(gap) = event {
            latest = max(latest ?? gap.to, gap.to)
            follow(event, wasInRun: wasInRun)
            check(settledBy: settles ? "a gap settled it" : nil)
        } else {
            latest = [latest, moment].compactMap(\.self).max()
            follow(event, wasInRun: wasInRun)
            check(settledBy: settles ? "the next moment settled it" : nil)
        }
    }

    /// Follows the moment under way, and with it what a change of file waits for. A gap settles both and begins no
    /// moment, also where it is what ends the run of a second opening.
    private mutating func follow(_ event: ProcessEvent, wasInRun: Bool) {
        guard !wasInRun || !told.isInRun else { return }
        if case .gap = event {
            change = nil
            underWay.isSettled = true
            return
        }
        if wasInRun {
            change = nil
            underWay = (latest, false)
        }
        guard let moment = SessionStreamHistory.moment(of: event), moment != underWay.moment else { return }
        if change == .theNextMoment {
            change = .thisMoment
            cases.insert("a change waited for the end of the next moment")
        } else {
            change = nil
        }
        underWay = (moment, false)
    }

    private mutating func take(_ step: SessionStreamHistory.OwnerStep) {
        switch step {
        case .settle:
            let settles = !told.isInRun
            told.settle()
            untold?.settle()
            if settles {
                change = nil
                underWay.isSettled = true
            }
            check(settledBy: settles ? "a quiet stream settled it" : nil)
        case let .change(recognizer):
            if recognizer.fullIdentity != told.engine.recognizer.fullIdentity {
                change = told.isInRun ? .theRun : underWay.isSettled ? .theNextMoment : .thisMoment
                if isOver {
                    cases.insert("a change \(told.isInRun ? "inside a resync" : "of file") took it back")
                }
            }
            told.replaceRecognizer(recognizer)
            untold?.replaceRecognizer(recognizer)
            check(settledBy: nil)
        case .subscribeAgain:
            if toldAt != nil, !isOver {
                cases.insert("the source failed before it was settled")
            }
            told.beginOpening(after: SessionStreamHistory.endReason)
            (untold, toldAt, isOver) = (nil, nil, false)
            check(settledBy: nil)
        }
    }

    /// The moment to tell it at after this event, if it is told there: never one the owner settled already.
    private mutating func momentToTell(after index: Int) -> Date? {
        let event = history.events[index]
        let next = history.events.dropFirst(index + 1).first.flatMap(SessionStreamHistory.moment)
        let settled = told.engine.settledThrough ?? .distantPast
        guard event == .resynchronized else {
            guard toldAt == nil, !told.isInRun, let moment = SessionStreamHistory.moment(of: event),
                  moment != next || history.streamEnds.contains(index), moment > settled, random.chance(4)
            else { return nil }
            cases.insert("told at a moment's end")
            return moment
        }
        guard let latest else { return nil }
        if toldAt != nil {
            cases.insert("told again after a resync")
            return latest
        }
        guard random.chance(25) else { return nil }
        if secondOpenings.contains(index) {
            // A provider with exact times tells it as of the subscription, before its first event.
            guard let next, next > latest else { return nil }
            cases.insert("told right after a second opening")
            return latest.addingTimeInterval(next.timeIntervalSince(latest) / 2)
        }
        guard latest > settled else { return nil }
        cases.insert(history.markers.contains(index) ? "told right after a resync" : "told right after the opening")
        return latest
    }

    /// Holds what the told seam says to what the other says, and to when the moment it was told at, and every change of
    /// file since, was settled.
    private mutating func check(settledBy settling: String?) {
        let snapshot = told.snapshot()
        if let settling, toldAt != nil, !isOver {
            isOver = true
            cases.insert(settling)
        }
        let mustSay = isOver && change == nil
        if snapshot.firstPassEnded != mustSay {
            problem = "the snapshot says \(snapshot.firstPassEnded)"
        }
        if mustSay != said.isOver {
            said = (mustSay, said.changes + 1)
            if mustSay, !due.isSubset(of: snapshot.sessions.map(\.root)) {
                problem = "it is over, and an agent known by then is not in the snapshot"
            }
        }
        due = []
        if toldAt != nil, !mustSay, !told.isInRun {
            var settled = told
            settled.settle()
            due = Set(settled.snapshot().sessions.filter { !$0.life.isEnded }.map(\.root))
            if !due.isSubset(of: snapshot.sessions.map(\.root)) {
                cases.insert(isOver ? "a change that settled showed an agent" : "an agent was known with it")
            }
        }
        compare(snapshot)
    }

    private mutating func compare(_ snapshot: SessionSnapshot) {
        guard var other = untold else { return }
        // Nothing else holds the seam while it is read here, or each event would copy the whole of it.
        untold = nil
        let otherSnapshot = other.snapshot()
        var says = SeamSays(otherSnapshot, attention: other.attention)
        says.firstPassEnded = said.isOver
        if SeamSays(snapshot, attention: told.attention) != says {
            problem = "it says another thing than one that was not told"
        }
        if snapshot.changeCount != otherSnapshot.changeCount + said.changes {
            problem = "its changes are counted another way"
        }
        while let event = other.next(for: Self.reader) {
            if told.next(for: Self.reader) != event {
                problem = "its reader is given another stream"
                break
            }
        }
        if told.hasEvent(for: Self.reader) {
            problem = "its reader is given more"
        }
        untold = other
    }
}
