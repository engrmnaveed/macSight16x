// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightSampling
import Testing

/// When the look under way began, and from when the provider is overdue: the lateness rule's own times, so a look that
/// begins at that time is on time and one an instant after is late (the provider's status, M2-00's sixth part).
extension LookSchedulerTests {
    static let lateness: SpanCauses = [.wokeLate, .overran]

    /// A schedule as a test leaves it.
    struct OverdueCase {
        var name: String
        var scheduler: LookScheduler
    }

    /// Schedules that leave the next look due at different points: on time, begun late within the tolerance, an
    /// attention change during a look or just before a slot, being turned off and on, a look under way, one that
    /// overran.
    static func overdueCases() -> [OverdueCase] {
        var background = LookScheduler()
        _ = background.beginLook(at: .zero)
        background.endLook(at: .milliseconds(10))
        _ = background.beginLook(at: .seconds(5))
        background.endLook(at: .milliseconds(5010))

        var watched = LookScheduler()
        watched.setConnectionAttention(Self.watched, at: .zero)
        _ = watched.beginLook(at: .zero)
        watched.endLook(at: .milliseconds(5))
        _ = watched.beginLook(at: .seconds(1))
        watched.endLook(at: .milliseconds(1005))

        var beganLate = background
        _ = beganLate.beginLook(at: .milliseconds(10200))
        beganLate.endLook(at: .milliseconds(10210))

        var changedDuringLook = LookScheduler()
        _ = changedDuringLook.beginLook(at: .zero)
        changedDuringLook.endLook(at: .milliseconds(10))
        _ = changedDuringLook.beginLook(at: .seconds(5))
        changedDuringLook.setProcessAttention(Self.watched, at: .milliseconds(5100))
        changedDuringLook.endLook(at: .milliseconds(5110))

        var watchedJustBefore = background
        watchedJustBefore.setProcessAttention(Self.watched, at: .milliseconds(9900))

        var turnedOnAgain = LookScheduler()
        _ = turnedOnAgain.beginLook(at: .zero)
        turnedOnAgain.endLook(at: .milliseconds(10))
        turnedOnAgain.switchOff()
        turnedOnAgain.switchOn(at: .milliseconds(7300))

        var underWay = background
        _ = underWay.beginLook(at: .seconds(10))

        var overran = LookScheduler()
        _ = overran.beginLook(at: .zero)
        overran.endLook(at: .milliseconds(10))
        _ = overran.beginLook(at: .seconds(5))
        overran.endLook(at: .seconds(12))

        return [
            OverdueCase(name: "background", scheduler: background),
            OverdueCase(name: "watched", scheduler: watched),
            OverdueCase(name: "began late within the tolerance", scheduler: beganLate),
            OverdueCase(name: "attention changed during a look", scheduler: changedDuringLook),
            OverdueCase(name: "watched from just before the next slot", scheduler: watchedJustBefore),
            OverdueCase(name: "turned off and on again", scheduler: turnedOnAgain),
            OverdueCase(name: "a look under way", scheduler: underWay),
            OverdueCase(name: "a look that overran", scheduler: overran),
        ]
    }

    @Test func `a look that begins at the time it is overdue from is on time, and one an instant after is late`() {
        for schedule in Self.overdueCases() {
            var scheduler = schedule.scheduler
            guard let overdue = scheduler.overdueAfter() else {
                Issue.record("\(schedule.name): no time it is overdue from")
                continue
            }
            // A look under way ends first, at once.
            if scheduler.isLookUnderWay {
                scheduler.endLook(at: scheduler.lookBegan ?? .zero)
            }
            guard let due = scheduler.nextDue() else {
                Issue.record("\(schedule.name): no look due")
                continue
            }
            if due <= overdue {
                var atIt = scheduler
                var after = scheduler
                let onTime = atIt.beginLook(at: overdue)?.causes ?? []
                let late = after.beginLook(at: overdue + .nanoseconds(1))?.causes ?? []
                #expect(onTime.isDisjoint(with: Self.lateness), "\(schedule.name): on time at \(overdue)")
                #expect(!late.isDisjoint(with: Self.lateness), "\(schedule.name): late after \(overdue)")
            } else {
                // A look that overran puts the next on the grid after its end, past the time it is overdue from.
                var next = scheduler
                let late = next.beginLook(at: due)?.causes ?? []
                #expect(late.contains(.overran), "\(schedule.name): the next look says the look before overran")
            }
        }
    }

    @Test func `the times a look is overdue from, schedule by schedule`() {
        let expected: [String: Duration] = [
            // The next slot, 10 s, and its tolerance; the look before began at 5 s.
            "background": .milliseconds(11250),
            "watched": .milliseconds(2250),
            // Begun at 10.2 s: its interval and tolerance after that come later than the slot's tolerance.
            "began late within the tolerance": .milliseconds(16450),
            // Watched from 5.1 s: the next slot is 6 s on the one-second grid.
            "attention changed during a look": .milliseconds(6250),
            // Watched from 9.9 s: the next slot is 10 s on the one-second grid, not before the change, and its
            // tolerance comes later than the look before's interval and tolerance.
            "watched from just before the next slot": .milliseconds(10250),
            // Turned on at 7.3 s: lateness counts from then.
            "turned off and on again": .milliseconds(13550),
            "a look under way": .milliseconds(16250),
            "a look that overran": .milliseconds(11250),
        ]
        for schedule in Self.overdueCases() {
            #expect(schedule.scheduler.overdueAfter() == expected[schedule.name], "\(schedule.name)")
        }
    }

    @Test func `a look under way keeps its own begin and overdue time when the provider is turned off and on`() {
        var scheduler = LookScheduler()
        _ = scheduler.beginLook(at: .zero)
        scheduler.endLook(at: .milliseconds(10))
        _ = scheduler.beginLook(at: .seconds(5))
        scheduler.switchOff()
        scheduler.switchOn(at: .seconds(7))
        // The look's events will carry 5 s: so does its begin, and it is overdue from its own time, not the switch-on.
        #expect(scheduler.lookBegan == .seconds(5))
        #expect(scheduler.overdueAfter() == .milliseconds(11250))
        // Off and on again past the look's own next slot: still the look's own time.
        scheduler.switchOff()
        scheduler.switchOn(at: .seconds(12))
        #expect(scheduler.lookBegan == .seconds(5))
        #expect(scheduler.overdueAfter() == .milliseconds(11250))
        // Once it ends, the next look is measured from the switch-on, as the lateness rule measures it.
        scheduler.endLook(at: .seconds(13))
        #expect(scheduler.lookBegan == nil)
        #expect(scheduler.overdueAfter() == .milliseconds(18250))
    }

    @Test func `turned on, a first look that has not begun is overdue an interval and tolerance after`() {
        var scheduler = LookScheduler()
        #expect(scheduler.overdueAfter() == nil)
        scheduler.noteTurnedOn(at: .seconds(3))
        // The first look is still due at once; the bound counts from the time it was turned on.
        #expect(scheduler.nextDue() == .zero)
        #expect(scheduler.overdueAfter() == .milliseconds(9250))
        _ = scheduler.beginLook(at: .seconds(3))
        #expect(scheduler.overdueAfter() == .milliseconds(9250))
        // Turned off before any look began, then on: the first look is measured from the switch-on.
        var again = LookScheduler()
        again.noteTurnedOn(at: .seconds(1))
        again.switchOff()
        #expect(again.overdueAfter() == nil)
        again.switchOn(at: .seconds(3))
        #expect(again.overdueAfter() == .milliseconds(9250))
    }

    @Test func `before its first look, and while turned off, the provider is never overdue`() {
        var scheduler = LookScheduler()
        #expect(scheduler.overdueAfter() == nil)
        #expect(scheduler.lookBegan == nil)
        _ = scheduler.beginLook(at: .milliseconds(3))
        #expect(scheduler.lookBegan == .milliseconds(3))
        #expect(scheduler.overdueAfter() == .milliseconds(6253))
        scheduler.endLook(at: .milliseconds(13))
        #expect(scheduler.lookBegan == nil)
        scheduler.switchOff()
        #expect(scheduler.overdueAfter() == nil)
    }
}
