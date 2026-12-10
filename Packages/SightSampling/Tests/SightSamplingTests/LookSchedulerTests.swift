// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightSampling
import Testing

/// When looks are due, which attention and interval each looks under, and what each says about the time before it.
struct LookSchedulerTests {
    static func at(_ seconds: Double) -> Duration {
        .milliseconds(Int64((seconds * 1000).rounded()))
    }

    static let watched = Attention(isWatched: true, focus: [])

    /// Begins and ends a look at once, at `seconds`, and returns its start.
    @discardableResult
    static func look(_ scheduler: inout LookScheduler, at seconds: Double, lasting: Double = 0.01) -> LookStart {
        let start = scheduler.beginLook(at: at(seconds))
        scheduler.endLook(at: at(seconds + lasting))
        return start
    }

    @Test func `the first look is due at once and is never late`() {
        var scheduler = LookScheduler()
        #expect(scheduler.nextDue() == .zero)
        let first = scheduler.beginLook(at: Self.at(3))
        #expect(first.causes.isEmpty)
        #expect(first.interval == .seconds(5))
    }

    @Test func `nobody watching, looks fall every five seconds`() {
        var scheduler = LookScheduler()
        Self.look(&scheduler, at: 0)
        #expect(scheduler.nextDue() == Self.at(5))
        Self.look(&scheduler, at: 5)
        #expect(scheduler.nextDue() == Self.at(10))
    }

    @Test func `no look is due while one is under way`() {
        var scheduler = LookScheduler()
        _ = scheduler.beginLook(at: .zero)
        #expect(scheduler.nextDue() == nil)
        scheduler.endLook(at: Self.at(0.2))
        #expect(scheduler.nextDue() == Self.at(5))
    }

    @Test func `watching takes effect from the next look, at the first one-second slot after the change`() {
        var scheduler = LookScheduler()
        Self.look(&scheduler, at: 0)
        Self.look(&scheduler, at: 10)
        scheduler.setConnectionAttention(Self.watched, at: Self.at(12.3))
        // Still the old interval until the next look begins.
        #expect(scheduler.intervalInForce == .seconds(5))
        #expect(scheduler.attentionInForce == .background)
        #expect(scheduler.nextDue() == Self.at(13))
        let next = Self.look(&scheduler, at: 13)
        #expect(next.causes.isEmpty)
        #expect(next.interval == .seconds(1))
        #expect(next.attention == Self.watched)
        #expect(scheduler.nextDue() == Self.at(14))
    }

    @Test func `back to the background, the next look is the next five-second slot`() {
        var scheduler = LookScheduler()
        scheduler.setProcessAttention(Self.watched, at: .zero)
        Self.look(&scheduler, at: 0)
        Self.look(&scheduler, at: 1)
        Self.look(&scheduler, at: 2)
        scheduler.setProcessAttention(.background, at: Self.at(2.5))
        #expect(scheduler.nextDue() == Self.at(5))
        #expect(Self.look(&scheduler, at: 5).causes.isEmpty)
    }

    @Test func `a change of attention during a look waits for the next look`() {
        var scheduler = LookScheduler()
        _ = scheduler.beginLook(at: .zero)
        scheduler.setConnectionAttention(Self.watched, at: Self.at(0.1))
        #expect(scheduler.attentionInForce == .background)
        scheduler.endLook(at: Self.at(0.2))
        #expect(scheduler.nextDue() == Self.at(1))
        #expect(scheduler.beginLook(at: Self.at(1)).attention == Self.watched)
    }

    @Test func `the two seams combined: one cannot lower what the other asked for`() {
        var scheduler = LookScheduler()
        let focus = Attention(isWatched: false, focus: [Fixture.key(42)])
        scheduler.setConnectionAttention(Self.watched, at: .zero)
        scheduler.setProcessAttention(focus, at: .zero)
        let start = scheduler.beginLook(at: .zero)
        #expect(start.attention == Attention(isWatched: true, focus: [Fixture.key(42)]))
        #expect(start.interval == .seconds(1))
        #expect(scheduler.connectionAttention == Self.watched)
        #expect(scheduler.processAttention == focus)
    }

    @Test func `a wakeup within the tolerance is on time and keeps the grid`() {
        var scheduler = LookScheduler()
        Self.look(&scheduler, at: 0)
        #expect(Self.look(&scheduler, at: 6.2).causes.isEmpty)
        #expect(scheduler.nextDue() == Self.at(10))
        #expect(Self.look(&scheduler, at: 9.9).causes.isEmpty)
        #expect(scheduler.nextDue() == Self.at(15))
    }

    @Test func `a late wakeup says the provider was not running, and the grid takes up at the next slot`() {
        var scheduler = LookScheduler()
        Self.look(&scheduler, at: 0)
        let late = Self.look(&scheduler, at: 63.4)
        #expect(late.causes == .wokeLate)
        #expect(scheduler.nextDue() == Self.at(65))
        #expect(Self.look(&scheduler, at: 65).causes.isEmpty)
    }

    @Test func `a look that overran moves the next to the slot after it, and that look says it fell behind`() {
        var scheduler = LookScheduler()
        Self.look(&scheduler, at: 0)
        Self.look(&scheduler, at: 5, lasting: 6.4)
        #expect(scheduler.nextDue() == Self.at(15))
        #expect(Self.look(&scheduler, at: 15).causes == .overran)
    }

    @Test func `a look that overran a little is followed at once, on time`() {
        var scheduler = LookScheduler()
        Self.look(&scheduler, at: 0)
        Self.look(&scheduler, at: 5, lasting: 5.5)
        #expect(scheduler.nextDue() == Self.at(10.5))
        #expect(Self.look(&scheduler, at: 10.5).causes.isEmpty)
        #expect(scheduler.nextDue() == Self.at(15))
    }

    @Test func `turned off, nothing is due; turned on, the next look says the person turned it off`() {
        var scheduler = LookScheduler()
        Self.look(&scheduler, at: 0)
        scheduler.switchOff()
        #expect(scheduler.isSwitchedOff)
        #expect(scheduler.nextDue() == nil)
        scheduler.switchOn(at: Self.at(31.2))
        #expect(scheduler.nextDue() == Self.at(35))
        #expect(Self.look(&scheduler, at: 35).causes == .switchedOff)
        #expect(Self.look(&scheduler, at: 40).causes.isEmpty)
    }

    // MARK: - A change of attention never erases lateness (the review's finding 1)

    @Test func `asleep, attention set on waking, a look a millisecond later: the lost span is still a gap`() {
        var scheduler = LookScheduler()
        Self.look(&scheduler, at: 0)
        scheduler.setConnectionAttention(Self.watched, at: Self.at(3600))
        // The slot at 5 stays due: the look is due at once.
        #expect(scheduler.nextDue() == Self.at(5))
        #expect(Self.look(&scheduler, at: 3600.001).causes == .wokeLate)
    }

    @Test func `a look that overran, with focus changed at its end: the lost slots are still a gap`() {
        var scheduler = LookScheduler()
        _ = scheduler.beginLook(at: .zero)
        scheduler.endLook(at: Self.at(12))
        scheduler.setProcessAttention(Attention(isWatched: false, focus: [Fixture.key(7)]), at: Self.at(12))
        #expect(scheduler.nextDue() == Self.at(15))
        #expect(Self.look(&scheduler, at: 15).causes == .overran)
    }

    @Test func `a change made while a look overruns its slot notes the overrun`() {
        var scheduler = LookScheduler()
        _ = scheduler.beginLook(at: .zero)
        scheduler.setConnectionAttention(Attention(isWatched: false, focus: [Fixture.key(7)]), at: Self.at(11))
        scheduler.endLook(at: Self.at(11.5))
        #expect(scheduler.nextDue() == Self.at(15))
        #expect(Self.look(&scheduler, at: 15).causes == .overran)
    }

    @Test func `a change made before the slot is due reschedules, faster or slower, and costs no gap`() {
        var scheduler = LookScheduler()
        Self.look(&scheduler, at: 0)
        scheduler.setConnectionAttention(Self.watched, at: Self.at(4))
        #expect(Self.look(&scheduler, at: 4).causes.isEmpty)
        scheduler.setConnectionAttention(.background, at: Self.at(4.5))
        #expect(scheduler.nextDue() == Self.at(5))
        #expect(Self.look(&scheduler, at: 5).causes.isEmpty)
        scheduler.setConnectionAttention(Self.watched, at: Self.at(5.2))
        scheduler.setConnectionAttention(.background, at: Self.at(5.4))
        #expect(scheduler.nextDue() == Self.at(10))
        #expect(Self.look(&scheduler, at: 10).causes.isEmpty)
    }

    // MARK: - A change at or after a due slot leaves it due (the second check's Q1)

    @Test func `a change after the slot but within its tolerance leaves the slot due now, on time`() {
        // The reviewer's first input: five seconds, looks at 0 and 5, focus changes at 10.5 before the timer fires.
        var scheduler = LookScheduler()
        Self.look(&scheduler, at: 0)
        Self.look(&scheduler, at: 5)
        scheduler.setProcessAttention(Attention(isWatched: false, focus: [Fixture.key(7)]), at: Self.at(10.5))
        #expect(scheduler.nextDue() == Self.at(10))
        #expect(Self.look(&scheduler, at: 10.5).causes.isEmpty)
        #expect(scheduler.nextDue() == Self.at(15))
    }

    @Test func `watched, a change a tenth of a second after the slot leaves it due now`() {
        // The reviewer's second input.
        var scheduler = LookScheduler()
        scheduler.setConnectionAttention(Self.watched, at: .zero)
        for second in 0 ... 9 {
            Self.look(&scheduler, at: Double(second))
        }
        scheduler.setProcessAttention(Attention(isWatched: false, focus: [Fixture.key(7)]), at: Self.at(10.1))
        #expect(scheduler.nextDue() == Self.at(10))
        #expect(Self.look(&scheduler, at: 10.1).causes.isEmpty)
        #expect(scheduler.nextDue() == Self.at(11))
    }

    @Test func `a change of interval after the slot leaves that slot due, then takes up the new grid`() {
        var scheduler = LookScheduler()
        Self.look(&scheduler, at: 0)
        Self.look(&scheduler, at: 5)
        scheduler.setConnectionAttention(Self.watched, at: Self.at(10.2))
        #expect(scheduler.nextDue() == Self.at(10))
        let start = Self.look(&scheduler, at: 10.2)
        #expect(start.causes.isEmpty)
        #expect(start.interval == .seconds(1))
        #expect(scheduler.nextDue() == Self.at(11))
        // Back to the background a moment after the next slot: that slot stays due too.
        scheduler.setConnectionAttention(.background, at: Self.at(11.1))
        #expect(scheduler.nextDue() == Self.at(11))
        #expect(Self.look(&scheduler, at: 11.1).causes.isEmpty)
        #expect(scheduler.nextDue() == Self.at(15))
    }

    // MARK: - Late only if late for its slot and for the look before (the second check's Q2)

    @Test func `a look late for its slot but within an interval and tolerance of the look before is not late`() {
        // The reviewer's spurious gap: watched, looks at 10.9 (late) and 11.62.
        var scheduler = LookScheduler()
        scheduler.setConnectionAttention(Self.watched, at: .zero)
        for second in 0 ... 9 {
            Self.look(&scheduler, at: Double(second))
        }
        #expect(Self.look(&scheduler, at: 10.9).causes == .wokeLate)
        #expect(scheduler.nextDue() == Self.at(11))
        #expect(Self.look(&scheduler, at: 11.62).causes.isEmpty)
        // A look more than an interval and tolerance after that one is late again.
        #expect(Self.look(&scheduler, at: 12.88).causes == .wokeLate)
    }

    @Test func `after the provider is turned on, the first look is judged from that moment`() {
        var scheduler = LookScheduler()
        Self.look(&scheduler, at: 0)
        scheduler.switchOff()
        scheduler.switchOn(at: Self.at(31.2))
        // Late for its slot at 35, but within an interval and tolerance of being turned on.
        #expect(Self.look(&scheduler, at: 36.3).causes == .switchedOff)
        scheduler.switchOff()
        scheduler.switchOn(at: Self.at(50.5))
        #expect(Self.look(&scheduler, at: 56.9).causes == [.switchedOff, .wokeLate])
    }

    // MARK: - After an overrun, a change at or after the due time leaves the look due now (the third check's F1)

    @Test func `background, watched asked during an overrun, background asked when the next look was due: due now`() {
        // The reviewer's smallest case: first look at 6.748 under the background, watched asked at 7.948 during it,
        // the look ends at 8.743 and the next is due at 9; background asked at 9.0 must not move it to 10.
        var scheduler = LookScheduler()
        _ = scheduler.beginLook(at: Self.at(6.748))
        scheduler.setConnectionAttention(Self.watched, at: Self.at(7.948))
        scheduler.endLook(at: Self.at(8.743))
        #expect(scheduler.nextDue() == Self.at(9))
        scheduler.setConnectionAttention(.background, at: Self.at(9))
        #expect(scheduler.nextDue() == Self.at(9))
    }

    @Test func `watched, a look overran to 11.3, background asked at 12: the look is due at 12, the gap runs 10 to 12`() {
        // The reviewer's hand case.
        var scheduler = LookScheduler()
        scheduler.setConnectionAttention(Self.watched, at: .zero)
        for second in 0 ... 9 {
            Self.look(&scheduler, at: Double(second))
        }
        Self.look(&scheduler, at: 10, lasting: 1.3)
        #expect(scheduler.nextDue() == Self.at(12))
        scheduler.setConnectionAttention(.background, at: Self.at(12))
        #expect(scheduler.nextDue() == Self.at(12))
        let start = scheduler.beginLook(at: Self.at(12))
        #expect(start.causes == .overran)
        #expect(start.interval == .seconds(5))
        scheduler.endLook(at: Self.at(12.01))
        #expect(scheduler.nextDue() == Self.at(15))
    }

    @Test func `the interval is one second watched and five otherwise`() {
        #expect(LookScheduler.interval(for: Self.watched) == .seconds(1))
        #expect(LookScheduler.interval(for: .background) == .seconds(5))
        #expect(LookScheduler.interval(for: Attention(isWatched: false, focus: [Fixture.key(9)])) == .seconds(5))
    }
}
