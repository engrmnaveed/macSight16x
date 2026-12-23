// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The ledger held to a plain reading of the same inputs (`ReferenceLedger`), over generated days and over the streams
/// the grouper is held to, for the whole day and for one subject, however the inputs come.
///
/// Each day comes in as generated, one call a moment, and is read after every call; as one batch in a random order;
/// in time order cut at random points, each piece shuffled; and one input a call in a random order that keeps the
/// ledger's contract: a connection's records in their own order.
///
/// It names the seed of the first day that fails. `SIGHT_FUZZ_SEED` sets the first seed (default 0) and
/// `SIGHT_FUZZ_COUNT` the number of days (default 100), as for the grouper; when the count is set, it prints what the
/// days reached.
struct DestinationLedgerPropertyTests {
    static let firstSeed = BurstGrouperPropertyTests.firstSeed
    static let count = BurstGrouperPropertyTests.count

    /// The inputs of one run, whatever made them.
    struct Day {
        let start: Date
        let scope: LedgerScope
        let limits: DestinationLedger.Limits
        let calls: [[BurstGrouper.Input]]

        var ledger: DestinationLedger {
            DestinationLedger(start: start, scope: scope, limits: limits)
        }

        var reference: ReferenceLedger {
            ReferenceLedger(start: start, scope: scope, limits: limits, moment: start)
        }
    }

    @Test func `the ledger gives what a plain reading of generated days gives, in each of four ways they come in`(
    ) throws {
        var reached = Reached()
        for offset in 0 ..< Self.count {
            let seed = Self.firstSeed &+ UInt64(offset)
            let day = try GeneratedDay(seed: seed)
            var random = SplitMix(seed: seed ^ 0x1ED9E5)
            for scope in [.wholeDay, day.scopes.randomElement(using: &random) ?? .wholeDay] {
                let run = Day(start: Clock.at(day.start), scope: scope, limits: day.limits, calls: day.calls)
                if let failure = try Self.check(run, &random, &reached) {
                    Issue.record("seed \(seed), \(scope == .wholeDay ? "the whole day" : "one subject"): \(failure)")
                    return
                }
            }
        }
        if BurstGrouperPropertyTests.environment["SIGHT_FUZZ_COUNT"] != nil {
            print("Ledger, \(Self.count) days from seed \(Self.firstSeed): \(reached)")
        }
        if Self.count >= 100 {
            #expect(reached.missing.isEmpty, "never reached: \(reached.missing)")
        }
    }

    @Test func `the ledger gives what a plain reading of the grouper's streams gives`() throws {
        var reached = Reached()
        for offset in 0 ..< Self.count {
            let seed = Self.firstSeed &+ UInt64(offset)
            let stream = try GeneratedStream(seed: seed)
            var random = SplitMix(seed: seed ^ 0x1ED9E5)
            let moments = stream.calls.flatMap(\.self).compactMap(\.moment)
            let run = Day(
                start: Bool.random(using: &random) ? Clock.start : moments.randomElement(using: &random) ?? Clock.start,
                scope: .wholeDay,
                limits: Ledgers.limits(users: 2, hosts: 1, endpoints: 1, gaps: 3),
                calls: stream.calls
            )
            if let failure = try Self.check(run, &random, &reached) {
                Issue.record("seed \(seed): \(failure)")
                return
            }
        }
    }

    static func check(_ run: Day, _ random: inout SplitMix, _ reached: inout Reached) throws -> String? {
        var ledger = run.ledger
        var reference = run.reference
        for (number, call) in run.calls.enumerated() {
            ledger.apply(call)
            reference.inputs += call
            reference.moment = moment(after: call, or: reference.moment, &random)
            if let difference = try difference(ledger.day(at: reference.moment), reference.day) {
                return "after call \(number): \(difference)"
            }
        }
        let moment = reference.moment
        let expected = try reference.day
        reached.note(expected, limits: run.limits)
        let all = reference.inputs
        reached.note(all, start: run.start)
        var batch = run.ledger
        batch.apply(all.shuffled(using: &random))
        if let difference = difference(batch.day(at: moment), expected) {
            return "one batch in a random order: \(difference)"
        }
        var pieces = run.ledger
        var piece: [BurstGrouper.Input] = []
        for input in inOrder(all) {
            piece.append(input)
            if Int.random(in: 0 ..< 100, using: &random) < 30 {
                pieces.apply(piece.shuffled(using: &random))
                piece = []
            }
        }
        pieces.apply(piece.shuffled(using: &random))
        if let difference = difference(pieces.day(at: moment), expected) {
            return "time order cut and shuffled: \(difference)"
        }
        var single = run.ledger
        for input in interleaved(all, &random) {
            single.apply([input])
        }
        return difference(single.day(at: moment), expected).map { "one input a call, in another order: \($0)" }
    }

    /// When the day is read after a call: at its latest moment, or up to an hour and a half later, so that what was
    /// read is now up to that moment and now behind it.
    private static func moment(
        after call: [BurstGrouper.Input], or last: Date, _ random: inout SplitMix
    ) -> Date {
        let latest = call.compactMap(\.moment).max() ?? last
        return latest.addingTimeInterval([0, 0, 30, 60, 61, 90, 5400].randomElement(using: &random) ?? 0)
    }

    /// Time order, a connection's records at a moment before a gap that starts at it. A watermark that read nothing
    /// comes first.
    static func inOrder(_ inputs: [BurstGrouper.Input]) -> [BurstGrouper.Input] {
        inputs.enumerated().sorted { one, two in
            (one.element.moment ?? .distantPast, one.element.rank, one.offset)
                < (two.element.moment ?? .distantPast, two.element.rank, two.offset)
        }.map(\.element)
    }

    /// Any order that keeps the ledger's contract: a random one of the inputs that wait, unless an earlier record of
    /// the same connection waits too.
    static func interleaved(_ inputs: [BurstGrouper.Input], _ random: inout SplitMix) -> [BurstGrouper.Input] {
        var waiting = inOrder(inputs)
        var result: [BurstGrouper.Input] = []
        while !waiting.isEmpty {
            // The earliest input can always come, so this ends.
            let index = Int.random(in: 0 ..< min(waiting.count, 40), using: &random)
            result.append(waiting.remove(at: canCome(waiting, index) ? index : 0))
        }
        return result
    }

    private static func canCome(_ waiting: [BurstGrouper.Input], _ index: Int) -> Bool {
        guard case let .connection(record) = waiting[index] else { return true }
        return !waiting[..<index].contains { input in
            if case let .connection(other) = input {
                other.id == record.id
            } else {
                false
            }
        }
    }
}
