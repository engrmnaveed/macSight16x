// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightStore
import Testing

/// What a store holds in made-up lives in which Sight was off or the clock was wrong (store.md §15.11). Each figure
/// that the documents give for one is worked out here. Those that hold for any life are in `FlowRunTimesTests`.
struct FlowRetentionClockTests {
    private static let day = FlowStoreFixture.day

    // MARK: - A right clock

    /// How often Sight ran after forty days of every day, and how old the oldest connection was at the most after a
    /// day's work, and in the end.
    struct Habit: Sendable {
        let every: Int
        let most: Int
        let end: Int
    }

    @Test(arguments: [
        Habit(every: 1, most: 30, end: 30), Habit(every: 2, most: 30, end: 29), Habit(every: 3, most: 30, end: 28),
        Habit(every: 7, most: 30, end: 29), Habit(every: 8, most: 30, end: 25), Habit(every: 10, most: 58, end: 51),
        Habit(every: 14, most: 56, end: 43), Habit(every: 20, most: 68, end: 61), Habit(every: 30, most: 58, end: 31),
        Habit(every: 45, most: 73, end: 46), Habit(every: 60, most: 88, end: 61),
    ])
    func `how old anything gets where Sight runs now and then`(habit: Habit) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.live(LivedRun.each(0 ... 39))
        let left = try await fixture.live(LivedRun.each((1 ... 40).map { 39 + $0 * habit.every }))
        #expect(left.map(\.oldest).max()?.rounded() == Double(habit.most))
        #expect(left.last?.oldest.rounded() == Double(habit.end))
    }

    /// For how many days Sight had run before it was off for how many, and on how many days after its return something
    /// was left that was too old.
    struct Away: Sendable, CustomTestStringConvertible {
        let lived: Int
        let off: Int
        let late: Int

        var testDescription: String {
            "\(lived) days, then \(off) off"
        }
    }

    @Test(arguments: [
        Away(lived: 41, off: 7, late: 0), Away(lived: 41, off: 9, late: 8), Away(lived: 41, off: 20, late: 14),
        Away(lived: 41, off: 60, late: 14), Away(lived: 400, off: 365, late: 14), Away(lived: 41, off: 1000, late: 14),
    ])
    func `after a while off the old goes two days a day and the new on time`(away: Away) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.live(LivedRun.each(0 ..< away.lived))
        let start = away.lived + away.off
        let left = try await fixture.live(LivedRun.each(start ... start + 70))
        #expect(left.filter { $0.oldest > 30 }.map(\.day) == Array(start ..< start + away.late))
        for day in left {
            #expect(day.stored.filter { $0 >= start } == Array(max(start, day.day - 29) ... day.day), "day \(day.day)")
        }
    }

    // MARK: - A clock that is behind

    /// At two days a day it would gain one a day, and nothing would go for as many days as the clock was behind.
    @Test(arguments: [false, true])
    func `a first day's work under a clock far behind holds nothing back`(isAfterErase: Bool) async throws {
        var fixture = try await FlowStoreFixture.make()
        if isAfterErase {
            try await fixture.live(LivedRun.each(0 ... 3))
            try await fixture.store.eraseActivity(at: Made.time(4 * Self.day))
            // The runs went too, and the pipeline opens its own again.
            fixture = try await FlowStoreFixture(
                flows: fixture.flows,
                store: fixture.store,
                looks: fixture.store.openRun(FlowStoreFixture.looksRun),
                exact: fixture.store.openRun(FlowStoreFixture.exactRun)
            )
        }
        try await fixture.runDay(at: -25 * 365 * Self.day)
        for left in try await fixture.live(LivedRun.each(5 ... 60)) {
            #expect(left.stored == Array(max(5, left.day - 29) ... left.day), "day \(left.day)")
        }
    }

    @Test func `nor does what is stored under one`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.live(LivedRun.each(0 ... 9, ahead: -25 * 365))
        for left in try await fixture.live(LivedRun.each(10 ... 70)) {
            #expect(left.stored == Array(max(10, left.day - 29) ... left.day), "day \(left.day)")
        }
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 30)
        #expect(try await fixture.number("SELECT count(*) FROM flow_hour WHERE hour < \(FlowRows.minute)") == 0)
    }

    // MARK: - A clock that is ahead

    /// Some days with the clock right, then some on which it was ahead by a number of days, and then it is right again.
    struct Ahead: Sendable, CustomTestStringConvertible {
        let lived: Int
        let wrong: Int
        let days: Int

        var testDescription: String {
            "\(lived) days, then \(wrong) of them \(days) days ahead"
        }
    }

    /// The second and the third come from a review: an earlier rule deleted everything for most of a year after them.
    @Test(arguments: [
        Ahead(lived: 11, wrong: 4, days: 364), Ahead(lived: 11, wrong: 9, days: 364),
        Ahead(lived: 3, wrong: 5, days: 364), Ahead(lived: 40, wrong: 17, days: 364),
        Ahead(lived: 11, wrong: 9, days: 60), Ahead(lived: 1, wrong: 28, days: 3650),
        Ahead(lived: 11, wrong: 28, days: 364), Ahead(lived: 40, wrong: 28, days: 60),
    ])
    func `one far ahead takes two days a day, and nothing once it is right again`(history: Ahead) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.live(LivedRun.each(0 ..< history.lived))
        let right = history.lived + history.wrong
        for left in try await fixture.live(LivedRun.each(history.lived ..< right, ahead: history.days)) {
            // Two days more on each, of which one has passed.
            #expect(abs(left.ahead - Double(left.day - history.lived + 1)) < 0.001, "day \(left.day)")
        }
        for left in try await fixture.live(LivedRun.each(right ... right + 365)) {
            #expect(left.stored.filter { $0 >= right } == Array(max(right, left.day - 29) ... left.day))
            #expect(left.oldest < 30, "day \(left.day)")
        }
    }

    /// It is so whether or not anything is stored under it.
    @Test(arguments: [1, 5])
    func `one far ahead under which nothing is stored takes no more`(wrong: Int) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.live(LivedRun.each(0 ... 10))
        let left = try await fixture.live(LivedRun.each(11 ... 10 + wrong, ahead: 364), storing: false)
        #expect(left.last?.stored == Array(0 ... 10))
        #expect(left.last.map { abs($0.ahead - Double(wrong)) < 0.001 } == true)
    }

    /// It looks the same as a week in which Sight was off.
    @Test func `one ahead by a week takes that week at once`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.live(LivedRun.each(0 ... 39))
        let left = try await fixture.live(LivedRun.each(40 ... 42, ahead: 7) + LivedRun.each(43 ... 80))
        #expect(left[0].stored == Array(18 ... 39), "of the 29 days that are not too old, seven are gone")
        #expect(left.map(\.ahead).max().map { $0.rounded() } == 7, "and no more on the days after it")
        #expect(left.last?.stored == Array(51 ... 80))
    }

    /// So does a Mac on which Sight runs for a day once a week.
    @Test func `one set forward by a week before each start is followed each time`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.live(LivedRun.each(0 ... 39))
        let runs = (1 ... 3).map { LivedRun(days: 39 + $0 ... 39 + $0, ahead: 7 * $0) }
        let left = try await fixture.live(runs)
        #expect(left.map { $0.ahead.rounded() } == [7, 14, 21])
        #expect(left.last?.stored == Array(34 ... 39))
    }

    /// A clock that was behind for a day, on a Mac that then runs Sight daily.
    @Test(arguments: [-9, -400])
    func `one that was behind keeps nothing longer where Sight runs daily`(ahead: Int) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.live(LivedRun.each(0 ... 39))
        try await fixture.live(LivedRun.each(40 ... 40, ahead: ahead))
        for left in try await fixture.live(LivedRun.each(41 ... 80)) {
            #expect(left.stored == Array(left.day - 29 ... left.day).filter { $0 != 40 }, "day \(left.day)")
        }
    }

    /// Then nothing else is left to say what the time is.
    @Test func `one that shows four weeks going by is believed`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.live(LivedRun.each(0 ... 10))
        let hours = "SELECT count(*) FROM flow_hour WHERE hour < \(FlowRows.minute + 11 * 86400)"
        let wrong = try await fixture.live(LivedRun.each(11 ... 38, ahead: 364))
        #expect(wrong.last.map { $0.ahead.rounded() } == 28)
        #expect(try await fixture.number(hours) == 11)
        let believed = try await fixture.live(LivedRun.each(39 ... 39, ahead: 364))
        #expect(believed.last.map { $0.ahead.rounded() } == 364)
        #expect(try await fixture.number(hours) == 0)
        // Until thirty days before the time it had shown, everything goes on the day on which it has ended.
        for left in try await fixture.live(LivedRun.each(40 ... 440)) {
            let kept = max(374, left.day - 29)
            #expect(left.stored == (left.day < kept ? [] : Array(kept ... left.day)), "day \(left.day)")
        }
    }

    // MARK: - By chance

    /// Any program can make connections, as many as it likes and whenever it likes.
    @Test(arguments: [5, 6])
    func `no connection has any part in the time ages are measured from`(seed: UInt64) async throws {
        var random = SeededGenerator(state: seed)
        let runs = LivedRun.withFaults(LivedRun.used(&random, until: 300), &random)
        let with = try await FlowStoreFixture.make().live(runs)
        let without = try await FlowStoreFixture.make().live(runs, storing: false)
        #expect(with.contains { !$0.stored.isEmpty } && without.allSatisfy(\.stored.isEmpty))
        #expect(with.map(\.ahead) == without.map(\.ahead))
    }

    /// What is deleted follows from that time alone, whatever became of the clock.
    @Test(arguments: [1, 2, 3, 4])
    func `a day leaves just what is not too old by the time ages are measured from`(seed: UInt64) async throws {
        var random = SeededGenerator(state: seed)
        let runs = LivedRun.withFaults(LivedRun.used(&random, until: 300), &random)
        let right = runs.filter { $0.ahead == 0 }.flatMap(\.days)
        let fixture = try await FlowStoreFixture.make()
        for left in try await fixture.live(runs) {
            let since = Double(left.day) + LivedRun.work + left.ahead - 30
            let kept = right.filter { $0 <= left.day && Double($0) + LivedRun.connection >= since }
            #expect(left.stored == kept, "day \(left.day)")
        }
    }
}
