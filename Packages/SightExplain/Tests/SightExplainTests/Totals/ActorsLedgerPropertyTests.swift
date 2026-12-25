// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// A day kept from read to read says at every read what the same inputs say when they are given at once. The days are
/// the ledger's and the grouper's own, with their environment variables, and each comes one call a moment.
@Suite(.timeLimit(.minutes(20)))
struct ActorsLedgerPropertyTests {
    /// Everything the pages read of a day's sums.
    struct Facts: Equatable {
        let actors: [ActorToday]
        let macOS: [ActorToday?]
        let watermark: Watermark?
        let readThrough: Observed<Date>
        let latestGapEnd: Date?
        let processGapEnds: Set<Date>
        let isBehind: Bool
        let mayHaveMissed: [Bool]

        init(_ today: ActorsToday, lives: [LedgerScope.Life] = []) {
            actors = today.actors
            macOS = [today.readAsMacOS, today.looksLikeMacOS]
            watermark = today.watermark
            readThrough = today.readThrough
            latestGapEnd = today.latestGapEnd
            processGapEnds = today.processGapEnds
            isBehind = today.isBehind
            mayHaveMissed = [today.mayHaveMissed] + lives.map { today.mayHaveMissed(during: $0) }
        }

        /// What differs, or `nil` when nothing does.
        func difference(from other: Facts) -> String? {
            guard self != other else { return nil }
            let facts: [(String, Bool)] = [
                ("actors", actors == other.actors), ("macOS", macOS == other.macOS),
                ("watermark", watermark == other.watermark), ("read through", readThrough == other.readThrough),
                ("gap ends", latestGapEnd == other.latestGapEnd && processGapEnds == other.processGapEnds),
                ("behind", isBehind == other.isBehind), ("missed", mayHaveMissed == other.mayHaveMissed),
            ]
            return facts.filter { !$0.1 }.map(\.0).joined(separator: ", ")
        }
    }

    /// What the days reached, so that a comparison of nothing with nothing is not taken for a pass.
    struct Reached {
        var reads = 0
        var ended = 0
        var open = 0
        var online = 0
    }

    /// The first difference between a day kept over these calls and the same day given whole, at each of its reads.
    static func check(
        _ calls: [[BurstGrouper.Input]], from start: Date, lives: [LedgerScope.Life], reached: inout Reached
    ) -> String? {
        var ledger = ActorsLedger(dayStart: start)
        var given: [BurstGrouper.Input] = []
        var moment = start
        for (number, call) in calls.enumerated() {
            ledger.apply(call, treatedAsBrowsers: [])
            given += call
            moment = max(moment, call.compactMap(\.moment).max() ?? moment)
            let kept = ActorsToday(ledger, connections: AgentsReading.knowsAll, at: moment)
            let whole = ActorsToday(given, dayStart: start, at: moment)
            if let difference = Facts(kept, lives: lives).difference(from: Facts(whole, lives: lives)) {
                return "after call \(number): \(difference)"
            }
            reached.reads += 1
            reached.online += kept.actors.count(where: \.isOnlineNow)
        }
        reached.ended += Set(given.compactMap(\.record).filter { $0.end != nil }.map(\.id)).count
        reached.open += ledger.openConnections
        return nil
    }

    @Test func `a generated day kept from read to read says what it says given whole`() throws {
        var reached = Reached()
        for offset in 0 ..< BurstGrouperPropertyTests.count {
            let seed = BurstGrouperPropertyTests.firstSeed &+ UInt64(offset)
            let day = try GeneratedDay(seed: seed)
            let lives = day.scopes.compactMap(\.life)
            if let failure = Self.check(day.calls, from: Clock.at(day.start), lives: lives, reached: &reached) {
                Issue.record("seed \(seed): \(failure)")
                return
            }
        }
        if BurstGrouperPropertyTests.count >= 100 {
            #expect(reached.reads > 1000 && reached.ended > 100 && reached.open > 10 && reached.online > 100)
        }
    }

    @Test func `the grouper's streams kept from read to read say what they say given whole`() throws {
        var reached = Reached()
        for offset in 0 ..< BurstGrouperPropertyTests.count {
            let seed = BurstGrouperPropertyTests.firstSeed &+ UInt64(offset)
            let stream = try GeneratedStream(seed: seed)
            if let failure = Self.check(stream.calls, from: Clock.start, lives: [], reached: &reached) {
                Issue.record("seed \(seed): \(failure)")
                return
            }
        }
    }

    /// A session can turn out to be a browser's at any moment of the day. From then on the ledger kept over it is the
    /// one that was given no place of it from the start, in everything it holds and not only in what it says.
    @Test func `a ledger kept while a session turns out to be a browser's is the one that always knew it`() throws {
        var hadPlaces = 0
        for offset in 0 ..< BurstGrouperPropertyTests.count {
            let seed = BurstGrouperPropertyTests.firstSeed &+ UInt64(offset)
            let day = try GeneratedDay(seed: seed)
            var random = SplitMix(seed: ~seed)
            guard let browser = Self.sessions(of: day.calls.flatMap(\.self)).randomElement(using: &random),
                  let session = browser.session else { continue }
            // After as many calls as this it is known. After the last one, an answer that brings nothing new says it.
            let turn = Int.random(in: 0 ... day.calls.count, using: &random)
            var kept = ActorsLedger(dayStart: Clock.at(day.start))
            var known = kept
            for (number, call) in (day.calls + [[]]).enumerated() {
                hadPlaces += number == turn && kept.inputs(of: browser).contains { input in
                    input.record.map { $0.subject == browser && $0.destination.naming != .notKept } ?? false
                } ? 1 : 0
                kept.apply(call, treatedAsBrowsers: number == turn ? [session] : [])
                known.apply(call, treatedAsBrowsers: [session])
                guard number < turn || kept == known else {
                    Issue.record("seed \(seed): known after \(turn) calls, not the same after \(number)")
                    return
                }
            }
        }
        if BurstGrouperPropertyTests.count >= 100 {
            #expect(hadPlaces > 20)
        }
    }

    /// The sessions that connections were made in, each once.
    static func sessions(of inputs: [BurstGrouper.Input]) -> [Subject] {
        var seen: Set<BurstKey.Subject> = []
        return inputs.compactMap(\.record).map(\.subject).filter { subject in
            subject.session != nil && seen.insert(BurstKey.Subject(subject)).inserted
        }
    }

    /// The page of a session, and its open row in Glance, are made from what the ledger still has of it, and say what
    /// they would over the whole day. The connections of other actors, which are not among it, prove by themselves that
    /// Sight only looked. So does the stretch that a source gives with them (`LedgerInputs`), and that is among it.
    @Test func `what is held of a session says of it what the whole day does`() throws {
        var entries = 0
        for offset in 0 ..< BurstGrouperPropertyTests.count {
            let seed = BurstGrouperPropertyTests.firstSeed &+ UInt64(offset)
            let day = try GeneratedDay(seed: seed)
            let start = Clock.at(day.start)
            let (ledger, all) = try Self.kept(day)
            let moment = all.compactMap(\.moment).max() ?? start
            for subject in Self.sessions(of: all) {
                let life = LedgerScope.Life(start: .seenSince(start))
                var whole = DestinationLedger(start: start, scope: LedgerScope(subject, life: life))
                var own = whole
                whole.apply(all)
                own.apply(ledger.inputs(of: subject))
                let theirs = whole.day(at: moment)
                let mine = own.day(at: moment).withSightings(theirs.coverage.hasSightings)
                guard own.day(at: moment).coverage.mayHaveMissed == theirs.coverage.mayHaveMissed else {
                    Issue.record("seed \(seed): what may have been missed")
                    return
                }
                if let difference = DestinationLedgerPropertyTests.difference(mine, theirs) {
                    Issue.record("seed \(seed): \(difference)")
                    return
                }
                entries += mine.entries.count
            }
        }
        if BurstGrouperPropertyTests.count >= 100 {
            #expect(entries > 100)
        }
    }

    /// A generated day kept over its calls, with everything it was given.
    static func kept(_ day: GeneratedDay) throws -> (ledger: ActorsLedger, all: [BurstGrouper.Input]) {
        let calls = try day.calls.map { try $0 + $0.stretchesOfLooks() }
        var ledger = ActorsLedger(dayStart: Clock.at(day.start))
        for call in calls {
            ledger.apply(call, treatedAsBrowsers: [])
        }
        return (ledger, calls.flatMap(\.self))
    }

    /// The lanes of the page too, which need more of a connection than its sum: when it carried what. Of one that was
    /// an app's before it was the session's not every count is held, so the lane may lean on none that is not.
    @Test func `the lanes drawn from what is held of a session are those of the whole day`() throws {
        var (drawn, wereAnothers) = (0, 0)
        for offset in 0 ..< BurstGrouperPropertyTests.count {
            let seed = BurstGrouperPropertyTests.firstSeed &+ UInt64(offset)
            let day = try GeneratedDay(seed: seed)
            let (ledger, all) = try Self.kept(day)
            let start = Clock.at(day.start)
            let moment = all.compactMap(\.moment).max() ?? start
            for subject in Self.sessions(of: all) {
                let scope = LedgerScope(subject, life: LedgerScope.Life(start: .seenSince(start)))
                let own = ledger.inputs(of: subject)
                let days = [all, own].map { inputs in
                    var ledger = DestinationLedger(start: start, scope: scope)
                    ledger.apply(inputs)
                    return ledger.day(at: moment)
                }
                for knowledge in [DayKnowledge.everything, .looks] {
                    let whole = SessionTraffic(all, of: days[0], knowing: knowledge)
                    guard SessionTraffic(own, of: days[1], knowing: knowledge) == whole else {
                        Issue.record("seed \(seed): another lane where \(whole.measure) is drawn")
                        return
                    }
                    drawn += whole.slices.count { $0.amount != .exact(0) }
                }
                let connections = SessionConnection.all(in: all, of: days[0])
                wereAnothers += connections.count { $0.firstOwn > 0 }
            }
        }
        if BurstGrouperPropertyTests.count >= 100 {
            #expect(drawn > 1000 && wereAnothers > 10, "\(drawn) slices, \(wereAnothers) that were another's")
        }
    }
}

private extension LedgerDay {
    /// The same day where that a connection was told of at looks is as given, whoever made it.
    func withSightings(_ hasSightings: Bool) -> LedgerDay {
        LedgerDay(
            start: start, scope: scope, entries: entries, rest: rest,
            coverage: LedgerCoverage(
                time: coverage.time, existence: coverage.existence, processes: coverage.processes,
                names: coverage.names, bytes: coverage.bytes, longestInterval: coverage.longestInterval,
                gaps: coverage.gaps, gapsLeftOut: coverage.gapsLeftOut, looks: coverage.looks,
                looksLeftOut: coverage.looksLeftOut, hasSightings: hasSightings,
                readThrough: coverage.readThrough, moment: coverage.moment, notFollowed: coverage.notFollowed,
                hasUnreadable: coverage.hasUnreadable
            )
        )
    }
}

private extension [BurstGrouper.Input] {
    /// The stretches that the connections told of at looks were seen in, a moment wider at both ends, so that each
    /// holds what the sightings themselves do.
    func stretchesOfLooks() throws -> [BurstGrouper.Input] {
        try compactMap(\.record).compactMap(CoveredTime.sightings).map { seen in
            try .lookedOnly(#require(LookedOnly(
                from: seen.lowerBound.addingTimeInterval(-0.001),
                to: seen.upperBound.addingTimeInterval(0.001),
                interval: .seconds(5)
            )))
        }
    }
}
