// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The grouper held to the plain reference over generated streams, in five ways of delivering each, with the
/// properties every grouping keeps.
///
/// Each stream is delivered as generated, one call a moment; as one batch in a random order; one input a call in time
/// order; cut at random points in time order, each piece shuffled; and one call a moment with each shuffled. Calls in
/// time order give what a batch gives, so the reference applied as one batch is the answer for the second, third and
/// fourth, and the reference applied call by call for the first and the last. The two references differ only in a
/// stream with a watermark behind moments already delivered: such a watermark changes nothing when it comes, while a
/// batch applies it in its place.
///
/// It names the seed of the first stream that fails. `SIGHT_FUZZ_SEED` sets the first seed (default 0) and
/// `SIGHT_FUZZ_COUNT` the number of streams (default 100); to run one failing stream again, set the seed it names and
/// a count of 1. When the count is set, it prints what the streams reached and how the deliveries compared.
struct BurstGrouperPropertyTests {
    static let environment = ProcessInfo.processInfo.environment
    static let firstSeed = environment["SIGHT_FUZZ_SEED"].flatMap(UInt64.init) ?? 0
    static let count = environment["SIGHT_FUZZ_COUNT"].flatMap(Int.init) ?? 100

    @Test func `the grouper gives what the plain reference gives, in each of five ways a stream comes in`() throws {
        var reached = Reached()
        for offset in 0 ..< Self.count {
            let seed = Self.firstSeed &+ UInt64(offset)
            let stream = try GeneratedStream(seed: seed)
            if let failure = Self.check(stream, &reached) {
                Issue.record("seed \(seed): \(failure)")
                return
            }
        }
        if Self.environment["SIGHT_FUZZ_COUNT"] != nil {
            print("Burst grouping, \(Self.count) streams from seed \(Self.firstSeed): \(reached)")
        }
        // The streams reach every rule: each way of sealing, each way of moving, a late member kept out.
        if Self.count >= 100 {
            #expect(reached.seals == ["quiet", "span", "gap", "limit"])
            #expect(reached.moved > 0 && reached.relocated > 0 && reached.emptied > 0)
            #expect(reached.gapInside > 0 && reached.alone > 0 && reached.notKept > 0)
            #expect(reached.behind > 0 && reached.acrossGap > 0)
        }
    }

    /// What the streams reached, to show that the test exercises each rule, and how the deliveries compared.
    struct Reached: CustomStringConvertible {
        var seals: Set<String> = []
        var moved = 0
        var relocated = 0
        var emptied = 0
        var gapInside = 0
        var acrossGap = 0
        var alone = 0
        /// Bursts of several connections whose destination is not kept.
        var notKept = 0
        var behind = 0
        var callsDifferFromBatch = 0
        var differingFacts: [String: Int] = [:]

        var description: String {
            "\(behind) with a watermark behind, \(callsDifferFromBatch) of them grouped otherwise in calls than in a "
                + "batch (\(differingFacts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" })); "
                + "\(moved) moves, \(relocated) to another subject or destination, \(emptied) bursts emptied, "
                + "\(gapInside) held lines with a gap inside, \(acrossGap) connections across a gap, "
                + "\(alone) late connections kept out of a burst's span, "
                + "\(notKept) bursts of several connections with no destination kept"
        }
    }

    static func check(_ stream: GeneratedStream, _ reached: inout Reached) -> String? {
        let all = stream.calls.flatMap(\.self)
        var byCalls = ReferenceGrouper(configuration: stream.configuration)
        if let failure = generated(stream, &byCalls) {
            return failure
        }
        var batch = ReferenceGrouper(configuration: stream.configuration)
        batch.apply(all)
        if let failure = compareReferences(stream, byCalls, batch, &reached) {
            return failure
        }
        note(byCalls, into: &reached)
        return deliveries(stream, byCalls: byCalls.all, batch: batch.all)
            ?? propertyFailure(stream, byCalls)
            ?? propertyFailure(stream, batch)
    }

    /// The stream as generated, checked against the reference call by call: the bursts not closed after every call,
    /// and every burst at the end.
    static func generated(_ stream: GeneratedStream, _ reference: inout ReferenceGrouper) -> String? {
        var grouper = BurstGrouper(configuration: stream.configuration)
        var closed: [Burst] = []
        for (number, call) in stream.calls.enumerated() {
            closed += grouper.apply(call)
            reference.apply(call)
            // A closed burst never changes again, so the closed ones are checked once, at the end.
            if let difference = difference(grouper.bursts, reference.live) {
                return "after call \(number), the bursts not closed: \(difference)"
            }
            if let failure = momentFailure(grouper) {
                return "after call \(number): \(failure)"
            }
        }
        if closed.contains(where: { !$0.isClosed }) {
            return "a burst was handed back before it closed"
        }
        if let difference = difference((closed + grouper.bursts).sorted { $0.id < $1.id }, reference.all) {
            return "at the end: \(difference)"
        }
        return nil
    }

    /// What must hold at every moment: no two bursts that are not closed carry one hold, and every burst shows only
    /// what its key says.
    static func momentFailure(_ grouper: BurstGrouper) -> String? {
        var holds: Set<HoldID> = []
        for burst in grouper.bursts {
            if case let .held(hold) = burst.line, !holds.insert(hold.id).inserted {
                return "two bursts not closed carry one hold"
            }
        }
        for state in grouper.states.all {
            let burst = state.burst(talking: nil)
            if BurstKey(subject: burst.subject, destination: burst.destination, line: burst.line) != state.key {
                return "\(burst.id) shows a subject, destination or line that is not its key's"
            }
        }
        return nil
    }

    /// The reference call by call against the reference as a batch: the same, unless a watermark came behind.
    static func compareReferences(
        _ stream: GeneratedStream,
        _ byCalls: ReferenceGrouper,
        _ batch: ReferenceGrouper,
        _ reached: inout Reached
    ) -> String? {
        if stream.hasWatermarkBehind {
            reached.behind += 1
        }
        guard let difference = differingFacts(byCalls.all, batch.all) else { return nil }
        guard stream.hasWatermarkBehind else {
            return "calls in time order differ from a batch: \(difference.joined(separator: ", "))"
        }
        reached.callsDifferFromBatch += 1
        for fact in difference {
            reached.differingFacts[fact, default: 0] += 1
        }
        let calls = byCalls.all
        let sorted = batch.all
        if let (one, two) = zip(calls, sorted).first(where: { $0 != $1 }) {
            let seals = "first differing seal: in calls \(seal(one)), in a batch \(seal(two))"
            reached.differingFacts[seals, default: 0] += 1
        }
        return nil
    }

    /// A seal's reason, and whether its time is before the burst's last activity, for a summary.
    static func seal(_ burst: Burst) -> String {
        guard let seal = burst.seal else { return "none" }
        return "\(seal.reason)" + (seal.time < burst.lastActivity ? " before its last activity" : "")
    }
}
