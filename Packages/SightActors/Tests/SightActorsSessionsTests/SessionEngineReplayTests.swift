// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What "no session" means after a change of registry file, held to what would have been: beside the engine, a second
/// one that had the file in use from the stream's first event, and room for every process. An answer of no session that
/// the engine does not say is in doubt must be one of no session there too, or, by the one stated limit, once each
/// signature is taken as read with its program (actors-and-agents §2, "An answer of no session has a rule of its own").
/// A failure names the seed that makes it.
@Suite("Session engine: no session, as if the file in use had been there from the start")
struct SessionEngineReplayTests {
    static let histories = (UInt64(0) ..< 300).map { ReplacedProgramHistory(seed: $0) }

    @Test func `every generated stream keeps the contract`() {
        let broken = Self.histories.compactMap { history -> String? in
            ProcessStreamAudit.violations(
                in: history.events, capabilities: .demo, personUserID: 501, finished: true
            ).first.map { "seed \(history.seed): \($0.rule) at \($0.index)" }
        }
        #expect(broken.isEmpty, "\(broken.prefix(5))")
    }

    @Test func `over streams of replaced programs, an answer of no session not in doubt is one of no session`() {
        var total = ChangeReplay.Tally()
        for history in Self.histories {
            var replay = ChangeReplay(limits: history.limits)
            for (index, event) in history.events.enumerated() {
                replay.take(event, then: history.steps[index] ?? [])
            }
            total.add(replay.tally, seed: history.seed)
        }
        #expect(total.problemCount == 0, "\(total.problems.prefix(5))")
        // The answers it is about are there in numbers: known to be none though something above started before the
        // change, and in doubt where the other engine does name a session (the counts are printed for the record).
        #expect(total.knownBelowOld >= 10000)
        #expect(total.doubtsThatWereReal >= 1000)
        #expect(total.keptKnown >= 1000)
        #expect(total.limit >= 1)
        print("Replays over streams of replaced programs:", total.counts)
    }

    @Test func `over the engine's own seeded streams, an answer of no session not in doubt is one of no session`() {
        var total = ChangeReplay.Tally()
        for history in SessionEnginePropertyTests.histories {
            var replay = ChangeReplay(limits: history.limits)
            for (index, event) in history.events.enumerated() {
                replay.take(event, then: history.ownerSteps(after: index))
            }
            total.add(replay.tally, seed: history.seed)
        }
        #expect(total.problemCount == 0, "\(total.problems.prefix(5))")
        // Every signature in these streams is read with its program, so the limit is never met.
        #expect(total.limit == 0)
        print("Replays over the engine's own streams:", total.counts)
    }
}

/// One stream through the engine as its owner has it, and through one that had the file in use from the first event.
struct ChangeReplay {
    /// What the answers of no session came to, over every event of a stream.
    struct Tally {
        var problems: [String] = []
        var problemCount: Int {
            problems.count
        }

        /// Answers not in doubt of processes that started before the change, or have an ancestor that did.
        var knownBelowOld = 0
        /// Those of them kept for a process that exited before the change.
        var keptKnown = 0
        /// Answers in doubt where the other engine names a session.
        var doubtsThatWereReal = 0
        /// Answers in doubt where it names none either.
        var doubtsForNothing = 0
        /// Answers not in doubt where the other engine names a session only because it took a program for an agent by
        /// its path before its signature was read, which showed that it is not: the stated limit.
        var limit = 0

        var counts: String {
            "known below older processes \(knownBelowOld) (kept after an exit \(keptKnown)), doubts that were real "
                + "\(doubtsThatWereReal), for nothing \(doubtsForNothing), by the stated limit \(limit)"
        }

        mutating func add(_ other: Tally, seed: UInt64) {
            problems += other.problems.map { "seed \(seed), \($0)" }
            knownBelowOld += other.knownBelowOld
            keptKnown += other.keptKnown
            doubtsThatWereReal += other.doubtsThatWereReal
            doubtsForNothing += other.doubtsForNothing
            limit += other.limit
        }
    }

    let limits: SessionEngineLimits
    var engine: Engine
    /// The engine that had the file in use from the first event, from the first change on.
    var other: Engine?
    /// Everything given so far, for the engine the next change starts.
    var given: [(event: ProcessEvent, steps: [SessionStreamHistory.OwnerStep])] = []
    /// Every record given of each process, in order.
    var records: [ProcessKey: [ObservedProcess]] = [:]
    /// When the latest change came, as the start of the latest process given before it.
    var changedAfter = Int64.min
    var exitedBeforeChange: Set<ProcessKey> = []
    var tally = Tally()

    init(limits: SessionEngineLimits) {
        self.limits = limits
        engine = Engine.fixture(limits: limits, opened: false)
    }

    mutating func take(_ event: ProcessEvent, then steps: [SessionStreamHistory.OwnerStep]) {
        switch event {
        case let .appeared(record), let .changed(record), let .exited(record):
            records[record.key, default: []].append(record)
        case .gap, .resynchronized, .firstPassEnded:
            break
        }
        engine.apply(event)
        other?.apply(event)
        given.append((event, []))
        for step in steps {
            engine.take([step])
            if case let .change(recognizer) = step {
                startOther(with: recognizer)
            } else {
                other?.take([step])
                given[given.count - 1].steps.append(step)
            }
        }
        compare(at: given.count - 1)
    }

    /// Starts the other engine anew: everything given so far, with this file from the first event.
    private mutating func startOther(with recognizer: AgentMatcher) {
        other = replayed(given.map(\.event), with: recognizer)
        changedAfter = records.keys.map(\.startMicroseconds).max() ?? .min
        exitedBeforeChange = Set(records.filter { $0.value.last?.exit != nil }.keys)
    }

    /// Holds every answer of no session the engine gives now to the other engine's. One whose process has news not
    /// resolved yet is still the file's before; inside a run no answer is.
    private mutating func compare(at index: Int) {
        guard let other, !engine.isInRun else { return }
        for (key, tracked) in engine.tracked where tracked.answer.session == nil && engine.news[key] == nil {
            let named = other.tracked[key]?.answer.session
            if tracked.mayHaveLostSession {
                if named == nil {
                    tally.doubtsForNothing += 1
                } else {
                    tally.doubtsThatWereReal += 1
                }
            } else if named == nil {
                if key.startMicroseconds <= changedAfter {
                    tally.knownBelowOld += 1
                    tally.keptKnown += exitedBeforeChange.contains(key) ? 1 : 0
                }
            } else if fuller.answersNoSession(for: key) {
                tally.limit += 1
            } else {
                tally.problems.append("event \(index): pid \(key.pid) is in a session it is known not to be in")
            }
        }
    }

    /// The other engine, had each signature that was read later come with the program's first record.
    private var fuller: Engine {
        var read: [ProcessKey: ObservedProcess] = [:]
        let events = given.reversed().map { item -> ProcessEvent in
            func withSignature(_ record: ObservedProcess) -> ObservedProcess {
                var record = record
                if !record.signing.isKnown, record.executablePath.isKnown, let later = read[record.key],
                   later.executablePath == record.executablePath
                {
                    record.signing = later.signing
                }
                read[record.key] = record
                return record
            }
            return switch item.event {
            case let .appeared(record): .appeared(withSignature(record))
            case let .changed(record): .changed(withSignature(record))
            case let .exited(record): .exited(withSignature(record))
            case .gap, .resynchronized, .firstPassEnded: item.event
            }
        }
        return replayed(events.reversed(), with: engine.recognizer)
    }

    /// An engine that had this file from the first event, and room for every process, after these events in place of
    /// those given.
    private func replayed(_ events: [ProcessEvent], with recognizer: AgentMatcher) -> Engine {
        var ample = limits
        ample.memoryCapacity = nil
        var fresh = Engine.fixture(registry: recognizer, limits: ample, opened: false)
        for (event, item) in zip(events, given) {
            fresh.apply(event)
            fresh.take(item.steps)
        }
        return fresh
    }
}

private extension Engine {
    func answersNoSession(for key: ProcessKey) -> Bool {
        tracked[key].map { $0.answer.session == nil } ?? false
    }
}
