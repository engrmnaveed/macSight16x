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

    /// A slot at 10 s with a tolerance of 1.25 s: when the look began, when the look before ended, and why it is late.
    struct LatenessCase: Sendable {
        var began: Double
        var ended: Double?
        var causes: SpanCauses

        init(_ began: Double, _ ended: Double?, _ causes: SpanCauses) {
            self.began = began
            self.ended = ended
            self.causes = causes
        }
    }

    static let lateness: [LatenessCase] = [
        LatenessCase(10, 6, []),
        LatenessCase(9.5, 6, []),
        LatenessCase(11.25, 6, []),
        LatenessCase(11.26, 6, .wokeLate),
        LatenessCase(63, 6, .wokeLate),
        LatenessCase(15, 11.4, .overran),
        LatenessCase(15, 11.25, .wokeLate),
        LatenessCase(11, 10.9, []),
        // A provider's first look has nothing before it to miss.
        LatenessCase(63, nil, []),
    ]

    @Test(arguments: lateness)
    func `a look later than its slot's tolerance is late, for the reason the look before it gives`(row: LatenessCase) {
        let found = GapRules.lateness(
            slot: .seconds(10),
            began: .milliseconds(Int64(row.began * 1000)),
            previousEnded: row.ended.map { .milliseconds(Int64($0 * 1000)) },
            tolerance: .milliseconds(1250)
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
