// SPDX-License-Identifier: Apache-2.0

@testable import SightStore
import Testing

/// When the store looks for what browsers' programs left under other actors (store.md §15.8).
struct FlowClearingScheduleTests {
    private static let day = FlowStoreFixture.day

    @Test func `it is due after a start, and then once in each UTC day`() {
        var schedule = FlowClearingSchedule()
        #expect(schedule.isDue(at: Made.time(100)))
        schedule.done(at: Made.time(100))
        #expect(!schedule.isDue(at: Made.time(101)) && !schedule.isDue(at: Made.time(Self.day - 1)))
        #expect(schedule.isDue(at: Made.time(Self.day)))
        #expect(schedule.isDue(at: Made.time(-1)), "a clock set back is of another day")
    }

    /// Asked once a minute, as the app does.
    @Test func `each failure doubles the wait, up to an hour`() {
        var schedule = FlowClearingSchedule()
        var tried: [Int] = []
        for minute in 0 ..< 300 where schedule.isDue(at: Made.time(Double(minute) * 60)) {
            tried.append(minute)
            schedule.failed(at: Made.time(Double(minute) * 60))
        }
        #expect(tried == [0, 10, 30, 70, 130, 190, 250])
        schedule.done(at: Made.time(300 * 60))
        #expect(!schedule.isDue(at: Made.time(301 * 60)))
        schedule.failed(at: Made.time(Self.day))
        #expect(schedule.isDue(at: Made.time(Self.day + 600)), "and the next begins again")
    }

    /// Nothing says then how long ago it failed.
    @Test func `after a failure a clock that was set back makes it due`() {
        var schedule = FlowClearingSchedule()
        schedule.failed(at: Made.time(5000))
        #expect(!schedule.isDue(at: Made.time(5000)) && schedule.isDue(at: Made.time(4999)))
    }
}
