// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The slices of a session's time held to its ledger, over the ledger's own generated days, and to transfers whose
/// every byte is known. Each names the seed of the first day that fails.
struct SessionTrafficPropertyTests {
    static func known(_ amount: SessionTraffic.Amount) -> UInt128 {
        switch amount {
        case let .exact(number), let .atLeast(number): UInt128(number)
        case .notKnown: 0
        }
    }

    static func isExact(_ amount: SessionTraffic.Amount) -> Bool {
        switch amount {
        case .exact: true
        case .atLeast, .notKnown: false
        }
    }

    /// One read of the data and the figures beside it: the lane never shows more than the sentence says, and shows all
    /// of it where no slice is short.
    @Test func `the slices never add up to more than the ledger, and to all of it where each is exact`() throws {
        var (whole, short) = (0, 0)
        for session in try SessionPagePropertyTests.sessions() {
            let moment = session.inputs.compactMap(\.moment).max() ?? session.day.start
            for asked in [moment, moment.addingTimeInterval(600)] {
                var ledger = DestinationLedger(start: session.day.start, scope: session.day.scope)
                ledger.apply(session.inputs)
                let day = ledger.day(at: asked)
                let knowledge = DayKnowledge(day, sources: nil, decide: false)
                let traffic = SessionTraffic(session.inputs, of: day, knowing: knowledge)
                #expect(traffic.slices.count <= SessionSlices.most)
                #expect(traffic.slices.first?.start == day.coverage.time.from)
                for (one, next) in zip(traffic.slices, traffic.slices.dropFirst()) {
                    #expect(one.end == next.start, "seed \(session.seed): two slices do not meet")
                }
                guard traffic.measure == .data else { continue }
                let sum = traffic.slices.reduce(UInt128(0)) { $0 + Self.known($1.amount) }
                let total = UInt128(day.bytes(of: session.subject.account).total.number ?? 0)
                let seed = "seed \(session.seed): \(sum) of \(total)"
                #expect(min(sum, UInt128(UInt64.max)) <= total, "\(seed)")
                if traffic.slices.allSatisfy({ Self.isExact($0.amount) }) {
                    #expect(sum == total, "\(seed)")
                    whole += 1
                } else {
                    short += 1
                }
                var random = SplitMix(seed: session.seed)
                let shuffled = session.inputs.shuffled(using: &random)
                #expect(SessionTraffic(shuffled, of: day, knowing: knowledge) == traffic, "\(seed)")
            }
        }
        if BurstGrouperPropertyTests.count >= 100 {
            #expect(whole > 0 && short > 0, "never reached: \(whole) whole, \(short) short")
        }
    }

    /// A slice with something missing in it is never exact: a gap, a stretch of looks, or what was not read.
    @Test func `no slice Sight could not see the whole of is exact`() throws {
        var doubted = 0
        for session in try SessionPagePropertyTests.sessions() {
            let knowledge = DayKnowledge(session.day, sources: nil, decide: false)
            let traffic = SessionTraffic(session.inputs, of: session.day, knowing: knowledge)
            var times: [(from: Date, to: Date)] = []
            for input in session.inputs {
                if case let .gap(gap) = input, gap.stream == .connections, gap.gap.reason.mayHaveMissed {
                    times.append((gap.gap.from, gap.gap.to))
                }
            }
            // The last slice may end after the time drawn does, and a gap from then on is not the session's.
            let drawnEnd = SessionSlices(of: session.day).end
            for slice in traffic.slices where times.contains(where: {
                $0.from < min(slice.end, drawnEnd) && $0.to > slice.start
            }) {
                #expect(!Self.isExact(slice.amount), "seed \(session.seed)")
                doubted += 1
            }
        }
        #expect(doubted > 0)
    }

    // MARK: Against what truly moved

    /// Transfers with every byte's moment known, told of by a source that counts each connection as often as it likes
    /// and misses what happens in a gap, but the counts after it.
    struct Truth {
        var moved: [(time: Double, bytes: UInt64)] = []
        var inputs: [BurstGrouper.Input] = []
        let length: Double

        init(seed: UInt64) throws {
            var random = SplitMix(seed: seed)
            length = Double(Int.random(in: 60 ... 9000, using: &random))
            let isMissing = Bool.random(using: &random)
            let gapStart = Double.random(in: 0 ... length, using: &random)
            let gap = gapStart ... min(length, gapStart + Double.random(in: 1 ... 900, using: &random))
            if isMissing {
                try inputs.append(Marks.gap(gap.lowerBound, gap.upperBound))
            }
            for _ in 0 ..< Int.random(in: 1 ... 12, using: &random) {
                let start = Double.random(in: 0 ... length * 0.95, using: &random)
                let end = Double.random(in: start ... length, using: &random)
                // One that begins in the gap is another matter: it is found when the gap ends.
                guard !isMissing || !gap.contains(start) else { continue }
                let steps = (0 ..< Int.random(in: 0 ... 30, using: &random)).map { _ in
                    (
                        time: Double.random(in: start ... end, using: &random),
                        bytes: UInt64.random(in: 1 ... 9000, using: &random)
                    )
                }.sorted { $0.time < $1.time }
                moved += steps
                let period = Double.random(in: 1 ... 200, using: &random)
                var readings = stride(from: start, to: end, by: period).map(\.self)
                if isMissing {
                    readings.removeAll { gap.contains($0) }
                }
                let endIsSeen = !isMissing || !gap.contains(end)
                let record = try Sessions.record(Places.host("api.b.example")).with { $0.firstSeen = start }
                func carried(by time: Double) -> Observed<ByteCounts> {
                    Record.carrying(steps.reduce(0) { $1.time <= time ? $0 + $1.bytes : $0 }, 0)
                }
                inputs += try readings.map { time in
                    try record.open(at: time).with { $0.bytes = carried(by: time) }.input
                }
                try inputs.append(record.with {
                    $0.end = endIsSeen ? end : gap.upperBound
                    $0.endIsExact = endIsSeen
                    $0.lastSeen = endIsSeen ? end : max(start, readings.last ?? start)
                    $0.bytes = carried(by: endIsSeen ? end : max(start, readings.last ?? start))
                }.input)
            }
            inputs.append(Marks.watermark(length))
        }

        func bytes(by time: Double) -> UInt128 {
            moved.reduce(0) { $1.time <= time ? $0 + UInt128($1.bytes) : $0 }
        }
    }

    /// Up to any slice's end the lane has never drawn more than had moved by then. Where every slice so far is exact
    /// it has drawn all that had moved by the slice before: data is at most one slice late.
    @Test func `no slice says more than had moved, and exact ones are at most one slice late`() throws {
        var exact = 0
        for seed in 0 ..< UInt64(max(200, BurstGrouperPropertyTests.count)) {
            let truth = try Truth(seed: seed)
            let scope = try LedgerScope(Sessions.claudeCode(), life: LedgerScope.Life(start: .began(Clock.at(0))))
            let day = Ledgers.day(truth.inputs, scope: scope, at: truth.length)
            let traffic = SessionTraffic(truth.inputs, of: day, knowing: .everything)
            var drawn: UInt128 = 0
            var areExact = true
            var before: UInt128 = 0
            for (place, slice) in traffic.slices.enumerated() {
                drawn += Self.known(slice.amount)
                areExact = areExact && Self.isExact(slice.amount)
                let now = truth.bytes(by: slice.end.timeIntervalSince(Clock.start))
                #expect(drawn <= now, "seed \(seed), slice \(place): \(drawn) of \(now)")
                if areExact {
                    #expect(drawn >= before, "seed \(seed), slice \(place): \(drawn), and \(before) had moved")
                    exact += 1
                }
                before = now
            }
        }
        #expect(exact > 1000)
    }
}
