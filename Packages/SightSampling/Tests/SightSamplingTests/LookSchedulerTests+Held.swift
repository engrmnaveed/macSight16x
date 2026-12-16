// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightSampling
import Testing

/// A look held behind a round of the fork watch, and a look that began late while it is under way (M2-00's seventh
/// part, from the review of the sixth): the first says the provider fell behind, the second keeps the status "behind"
/// until it ends.
extension LookSchedulerTests {
    /// A scheduler whose first look ran from 0 s to 10 ms: the next is due at 5 s, late after 6.25 s.
    static func afterFirstLook() -> LookScheduler {
        var scheduler = LookScheduler()
        _ = scheduler.beginLook(at: .zero)
        scheduler.endLook(at: .milliseconds(10))
        return scheduler
    }

    @Test func `a look held behind a round that ended past its slot's tolerance says the provider fell behind`() {
        // The round began at 4.99 s and its reads returned at 7 s; the look due at 5 s waited for it.
        var held = Self.afterFirstLook()
        held.noteRoundHeldLook(until: .seconds(7))
        let start = held.beginLook(at: .seconds(7))
        #expect(start?.causes == [.overran])
        #expect(start.map { GapRules.reason(for: $0.causes) } == .fellBehind)
        // The same late look with no round before it: the provider was not woken in time.
        var notHeld = Self.afterFirstLook()
        #expect(notHeld.beginLook(at: .seconds(7))?.causes == [.wokeLate])
    }

    @Test func `a round that ended within the tolerance does not make a later look a fall behind`() {
        // The round held the look until 5.5 s, inside the slot's tolerance; the look then began only at 7 s.
        var scheduler = Self.afterFirstLook()
        scheduler.noteRoundHeldLook(until: .milliseconds(5500))
        #expect(scheduler.beginLook(at: .seconds(7))?.causes == [.wokeLate])
    }

    @Test func `a look that began late says so while it is under way, and a look on time does not`() {
        var scheduler = Self.afterFirstLook()
        #expect(!scheduler.lookUnderWayIsLate)
        _ = scheduler.beginLook(at: .seconds(7))
        #expect(scheduler.lookUnderWayIsLate)
        // Its own time is not yet overdue: the status reads behind from this flag, not from overdue.
        #expect(scheduler.overdueAfter().map { $0 > .seconds(7) } == true)
        scheduler.endLook(at: .milliseconds(7010))
        #expect(!scheduler.lookUnderWayIsLate)
        _ = scheduler.beginLook(at: .seconds(10))
        #expect(!scheduler.lookUnderWayIsLate)
        scheduler.endLook(at: .milliseconds(10010))
        // Late because the look before overran.
        _ = scheduler.beginLook(at: .seconds(15))
        scheduler.endLook(at: .seconds(22))
        _ = scheduler.beginLook(at: .seconds(25))
        #expect(scheduler.lookUnderWayIsLate)
    }
}
