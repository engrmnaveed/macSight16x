// SPDX-License-Identifier: Apache-2.0

@testable import SightStore
import Testing

/// How long the vitals stay where Sight is opened now and then, and what a clock that is ahead takes of them (store.md
/// §6). The rule by which ages are measured is the connections', and is tested by itself in `FlowRunTimesTests`.
struct VitalsRetentionVisitTests {
    /// How often Sight is opened after thirty days of every day, and how many days old the oldest row of a quarter of
    /// an hour and of an hour then was at the most, after a visit.
    struct Habit: Sendable, CustomTestStringConvertible {
        let every: Int
        let quarterHours: Int
        let hours: Int

        var testDescription: String {
            "every \(every) days"
        }
    }

    /// These are the figures of store.md §6.
    @Test(arguments: [
        Habit(every: 1, quarterHours: 30, hours: 365), Habit(every: 2, quarterHours: 30, hours: 365),
        Habit(every: 3, quarterHours: 30, hours: 365), Habit(every: 7, quarterHours: 30, hours: 365),
        Habit(every: 8, quarterHours: 30, hours: 365), Habit(every: 10, quarterHours: 58, hours: 393),
        Habit(every: 20, quarterHours: 68, hours: 403), Habit(every: 30, quarterHours: 58, hours: 393),
        Habit(every: 45, quarterHours: 73, hours: 408),
    ])
    func `nothing stays longer than the documents say`(habit: Habit) async throws {
        let mac = try await VisitedMac()
        try await mac.open(on: 0 ..< 30)
        let left = try await mac.open(on: (1 ... 20).map { 29 + $0 * habit.every })
        let longer = habit.every <= 8 ? 0.0 : 26 + Double(habit.every)
        // A visit goes on for some minutes after its work.
        let visit = 0.01
        #expect(left.allSatisfy { $0.oldestMinute < 2 + visit })
        #expect(left.allSatisfy { $0.oldestQuarterHour < 31 + longer + visit })
        #expect(left.allSatisfy { $0.oldestHour < 365 + longer + visit })
        #expect(left.map(\.oldestQuarterHour).max()?.rounded() == Double(habit.quarterHours))
        #expect(left.map(\.oldestHour).max()?.rounded() == Double(habit.hours))
    }

    /// A pull adds seven days to the coarse tiers at the most, and a minute stays until its day was added. Days on
    /// which Sight did not run hold none, and are none of the seven.
    @Test func `the minutes go too where each visit is short`() async throws {
        let mac = try await VisitedMac()
        let days = (0 ... 9).map { $0 * 45 }
        let left = try await mac.open(on: days, pulls: 1)
        #expect(left.allSatisfy { $0.oldestMinute < 2.01 })
        #expect(left.last?.hours.filter { $0 >= 0 } == days.dropLast(), "each visit is in the hours")
    }

    /// A clock that is ahead by some days on some visits, and how many days early things have gone after each of them.
    struct Ahead: Sendable, CustomTestStringConvertible {
        let days: Int
        let early: [Int]

        var testDescription: String {
            "\(days) days ahead for \(early.count)"
        }
    }

    /// One far ahead takes two days' worth a day, of which one has passed. One ahead by eight days or less looks like a
    /// Mac that was off for as long, and takes those days at once and no more.
    @Test(arguments: [Ahead(days: 364, early: [1, 2, 3, 4]), Ahead(days: 7, early: [7, 7, 7])])
    func `a clock that is ahead takes no more than the documents say`(clock: Ahead) async throws {
        let mac = try await VisitedMac()
        try await mac.open(on: 0 ..< 40)
        let right = 40 + clock.early.count
        let wrong = try await mac.open(on: 40 ..< right, ahead: clock.days)
        for (index, early) in clock.early.enumerated() {
            let since = 40 + index + early
            #expect(wrong[index].quarterHours == Array(since - 30 ..< 40), "day \(40 + index)")
            #expect(wrong[index].hours == Array(since - 364 ..< 40), "day \(40 + index)")
        }
        // What is stored once it is right goes at its time, and what is from before stays gone, and no more with it.
        // What the wrong clock stored stands on days to come.
        for (day, left) in try await zip(right..., mac.open(on: right ..< right + 40)) {
            let since = max(day - 30, right - 1 + (clock.early.last ?? 0) - 30)
            let kept = left.quarterHours.filter { $0 < day }
            #expect(kept == (since ..< day).filter { $0 < 40 || $0 >= right }, "day \(day)")
            #expect(left.oldestHour < 365.01, "day \(day)")
        }
    }
}
