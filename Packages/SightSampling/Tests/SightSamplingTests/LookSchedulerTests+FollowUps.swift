// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightSampling
import Testing

/// The follow-ups from the third check of M2-00's second part, each with the reviewer's case.
extension LookSchedulerTests {
    // MARK: - After an overrun, a change at or after the due time leaves the look due now (F1)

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

    @Test func `watched, a look overran to 11.3, background asked at 12: due at 12, the gap runs 10 to 12`() {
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
        #expect(start?.causes == .overran)
        #expect(start?.interval == .seconds(5))
        scheduler.endLook(at: Self.at(12.01))
        #expect(scheduler.nextDue() == Self.at(15))
    }

    // MARK: - A look begins only at or after it is due (F2)

    @Test func `a begin before the look is due is refused, so the span after the look before still gets its gap`() {
        // The reviewer's case: looks at 0 and 0.01 (early for the slot at 5), then 11.25. Taken as a look, the early
        // begin left 11.24 s with no gap.
        var scheduler = LookScheduler()
        Self.look(&scheduler, at: 0)
        let before = scheduler
        #expect(scheduler.beginLook(at: Self.at(0.01)) == nil)
        scheduler.endLook(at: Self.at(0.02))
        #expect(scheduler == before)
        #expect(scheduler.nextDue() == Self.at(5))
        #expect(scheduler.beginLook(at: Self.at(4.999)) == nil)
        #expect(Self.look(&scheduler, at: 11.25).causes == .wokeLate)
    }

    // MARK: - No wasted read after a kept slot (F3)

    @Test func `an on-time look in a kept slot takes the new grid's latest slot, so no read follows at once`() {
        // The reviewer's case: after a kept 5 s slot, watched asked at 11 and a look at 11.2, on time for its slot at
        // 10, put the next look at 11.21: a whole read 10 ms after the one before.
        var scheduler = LookScheduler()
        Self.look(&scheduler, at: 0)
        Self.look(&scheduler, at: 5)
        scheduler.setConnectionAttention(Self.watched, at: Self.at(11))
        #expect(scheduler.nextDue() == Self.at(10))
        let start = Self.look(&scheduler, at: 11.2)
        #expect(start.causes.isEmpty)
        #expect(start.interval == .seconds(1))
        #expect(scheduler.nextDue() == Self.at(12))
        #expect(Self.look(&scheduler, at: 12).causes.isEmpty)
        #expect(scheduler.nextDue() == Self.at(13))
    }

    // MARK: - The mutations the third check found surviving

    @Test func `a change exactly at the due slot keeps that slot, with its interval and its tolerance`() {
        // Taken as a change before the slot, it would move the look to the one-second grid, and a look at 10.3 would
        // be late for it.
        var scheduler = LookScheduler()
        Self.look(&scheduler, at: 0)
        Self.look(&scheduler, at: 5)
        scheduler.setConnectionAttention(Self.watched, at: Self.at(10))
        #expect(scheduler.nextDue() == Self.at(10))
        let start = Self.look(&scheduler, at: 10.3)
        #expect(start.causes.isEmpty)
        #expect(start.interval == .seconds(1))
        #expect(scheduler.nextDue() == Self.at(11))
    }

    @Test func `a look in a kept slot is judged on time by the slot's interval, not by the interval asked for`() {
        // On time for the five-second slot at 10 (tolerance 1.25 s), though late by the one-second grid asked for.
        var scheduler = LookScheduler()
        Self.look(&scheduler, at: 0)
        Self.look(&scheduler, at: 5)
        scheduler.setConnectionAttention(Self.watched, at: Self.at(10.1))
        #expect(Self.look(&scheduler, at: 11.2).causes.isEmpty)
        #expect(scheduler.nextDue() == Self.at(12))
    }

    @Test func `after an overrun, whether the next look comes at once is judged by the slot's interval`() {
        // Watched; a look at 10 ends at 11.5, past the one-second slot's tolerance; background asked at 11.6 keeps that
        // slot. Judged by the five-second interval asked for, 11.5 would be within the tolerance and the look due at
        // 11.5; judged by the slot's own, it is due at 12.
        var scheduler = LookScheduler()
        scheduler.setConnectionAttention(Self.watched, at: .zero)
        for second in 0 ... 9 {
            Self.look(&scheduler, at: Double(second))
        }
        Self.look(&scheduler, at: 10, lasting: 1.5)
        scheduler.setConnectionAttention(.background, at: Self.at(11.6))
        #expect(scheduler.nextDue() == Self.at(12))
        #expect(Self.look(&scheduler, at: 12).causes == .overran)
    }

    // MARK: - Nested intervals

    @Test func `the watched interval divides the background interval, so the two grids are nested`() {
        let background = LookScheduler.backgroundInterval.components
        let watched = LookScheduler.watchedInterval.components
        let backgroundNanoseconds = background.seconds * 1_000_000_000 + background.attoseconds / 1_000_000_000
        let watchedNanoseconds = watched.seconds * 1_000_000_000 + watched.attoseconds / 1_000_000_000
        #expect(watchedNanoseconds > 0)
        #expect(backgroundNanoseconds > watchedNanoseconds)
        #expect(backgroundNanoseconds % watchedNanoseconds == 0)
    }

    @Test func `no look begins while one is under way`() {
        var scheduler = LookScheduler()
        #expect(scheduler.beginLook(at: .zero) != nil)
        let during = scheduler
        #expect(scheduler.beginLook(at: Self.at(9)) == nil)
        #expect(scheduler == during)
        scheduler.endLook(at: Self.at(9.5))
        #expect(scheduler.nextDue() == Self.at(10))
    }
}
