// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightSampling
import Testing

/// The provider's own gaps: which reason a lost span gets, when a look is late, and the span a gap covers.
struct GapRulesTests {
    /// What went wrong, and the reason the gap is reported with.
    static let reasons: [(causes: SpanCauses, reason: GapReason?)] = [
        ([], nil),
        (.wokeLate, .notRunning),
        (.overran, .fellBehind),
        (.hitCap, .fellBehind),
        ([.overran, .hitCap], .fellBehind),
        ([.hitCap, .wokeLate], .fellBehind),
        (.sourceFailed, .sourceFailed),
        ([.sourceFailed, .wokeLate], .sourceFailed),
        ([.sourceFailed, .hitCap, .overran], .sourceFailed),
        (.switchedOff, .switchedOff),
        ([.switchedOff, .sourceFailed, .hitCap, .overran, .wokeLate], .switchedOff),
        ([.switchedOff, .wokeLate], .switchedOff),
    ]

    @Test(arguments: reasons)
    func `a lost span is reported with the first reason that applies`(causes: SpanCauses, reason: GapReason?) {
        #expect(GapRules.reason(for: causes) == reason)
    }

    @Test func `every combination of causes has the reason of its first cause`() {
        let order: [(SpanCauses, GapReason)] = [
            (.switchedOff, .switchedOff), (.sourceFailed, .sourceFailed), (.overran, .fellBehind),
            (.hitCap, .fellBehind), (.wokeLate, .notRunning),
        ]
        for bits in UInt8(0) ..< 32 {
            let causes = SpanCauses(rawValue: bits)
            let expected = order.first { causes.contains($0.0) }?.1
            #expect(GapRules.reason(for: causes) == expected, "causes \(bits)")
        }
    }

    /// A slot at 10 s on a five-second grid, so a tolerance of 1.25 s: when the look before began and ended, when this
    /// look began, and why it is late.
    struct LatenessCase: Sendable {
        var previousBegan: Double?
        var ended: Double?
        var began: Double
        var causes: SpanCauses

        init(_ previousBegan: Double?, _ ended: Double?, _ began: Double, _ causes: SpanCauses) {
            self.previousBegan = previousBegan
            self.ended = ended
            self.began = began
            self.causes = causes
        }
    }

    static let lateness: [LatenessCase] = [
        LatenessCase(5, 6, 10, []),
        LatenessCase(5, 6, 9.5, []),
        LatenessCase(5, 6, 11.25, []),
        LatenessCase(5, 6, 11.26, .wokeLate),
        LatenessCase(5, 6, 63, .wokeLate),
        LatenessCase(5, 11.4, 15, .overran),
        LatenessCase(5, 11.25, 15, .wokeLate),
        LatenessCase(5, 10.9, 11, []),
        // Late for its slot, but within an interval and tolerance of the look before: nothing went unobserved for
        // longer than the stream promises.
        LatenessCase(6.2, 6.3, 11.4, []),
        LatenessCase(6.2, 6.3, 12.45, []),
        LatenessCase(6.2, 6.3, 12.46, .wokeLate),
        LatenessCase(6.2, 12.0, 12.9, .overran),
        // A provider's first look has nothing before it to miss.
        LatenessCase(nil, nil, 63, []),
    ]

    @Test(arguments: lateness)
    func `a look is late only if later than its slot's tolerance and than an interval after the look before`(
        row: LatenessCase
    ) {
        let found = GapRules.lateness(
            slot: .seconds(10),
            interval: .seconds(5),
            began: .milliseconds(Int64(row.began * 1000)),
            previousBegan: row.previousBegan.map { .milliseconds(Int64($0 * 1000)) },
            previousEnded: row.ended.map { .milliseconds(Int64($0 * 1000)) }
        )
        #expect(found == row.causes)
    }

    @Test func `the tolerance is a quarter of the interval`() {
        #expect(GapRules.wakeTolerance(for: .seconds(5)) == .milliseconds(1250))
        #expect(GapRules.wakeTolerance(for: .seconds(1)) == .milliseconds(250))
    }

    @Test func `a gap runs from the last completed look to the look that follows the loss`() {
        let gap = GapRules.gap(lastCompletedLook: Fixture.at(5), look: Fixture.at(25), causes: .hitCap)
        #expect(gap == ObservationGap(from: Fixture.at(5), to: Fixture.at(25), reason: .fellBehind))
    }

    @Test func `there is no gap without a cause, before a first completed look, or without length`() {
        #expect(GapRules.gap(lastCompletedLook: Fixture.at(5), look: Fixture.at(25), causes: []) == nil)
        #expect(GapRules.gap(lastCompletedLook: nil, look: Fixture.at(25), causes: .sourceFailed) == nil)
        #expect(GapRules.gap(lastCompletedLook: Fixture.at(25), look: Fixture.at(25), causes: .wokeLate) == nil)
        #expect(GapRules.gap(lastCompletedLook: Fixture.at(30), look: Fixture.at(25), causes: .wokeLate) == nil)
    }
}
