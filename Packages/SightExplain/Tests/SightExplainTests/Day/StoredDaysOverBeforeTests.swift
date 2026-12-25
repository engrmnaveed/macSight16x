// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// What a page was told of soon after midnight as going on, and what turns out to have been over before the day began.
///
/// The store learns of an end after it happened. The run that the last start of Sight left has none until this start
/// opens its own, which can be the next morning, and it is then over since it was last read. What was read just before
/// midnight can be stored just after it.
@Suite(.timeLimit(.minutes(20)))
struct StoredDaysOverBeforeTests {
    /// What the activity page says of what may be missing, by what the book was told.
    private static func coverage(_ page: DayPage) -> TimelineCoverage {
        var coverage = TimelineCoverage()
        for input in page.inputs {
            switch input {
            case let .connection(record): coverage.count(record)
            case let .lookedOnly(stretch): coverage.count(stretch)
            case .gap, .watermark: break
            }
        }
        return coverage
    }

    /// Holds that a page says of the day what one that is opened now says.
    private static func expectAsOpenedNow(_ page: DayPage, over store: DayStore, at moment: Double) async throws {
        var other = DayPage(over: store)
        try await other.read(at: moment)
        #expect(page.stretches == other.stretches)
        #expect(page.bursts.map(\.id) == other.bursts.map(\.id))
        #expect(BurstGrouperPropertyTests.difference(page.bursts, other.bursts) == nil)
        #expect(page.ledger(at: moment) == other.ledger(at: moment))
        #expect(page.actors(at: moment).actors == other.actors(at: moment).actors)
        #expect(page.gaps == other.gaps && page.readThrough == other.readThrough)
    }

    // MARK: - A run

    /// Sight was gone in the evening, and has started again. A page asks before the pipeline has opened a run, and
    /// again once it has. The time in which the last start looked is not of this day.
    @Test(arguments: [ProviderCapabilities.sampling, .contentFilter(watchOnly: true)])
    func `a run of the evening before does not go on for good`(next: ProviderCapabilities) async throws {
        var day = MadeDay()
        let evening = try day.open(at: -600)
        try day.read(evening, through: -50)
        day.startAgain()
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 10)
        #expect(page.stretches.map(\.to) == [nil], "nothing says yet that it is over")

        try await store.change { day in
            try day.gap(-50, 20)
            try day.end(evening, at: -50)
            let run = try day.open(next, at: 20)
            try day.add(1, in: run, at: 30)
            try day.end(1, lastSeen: 35, at: 40)
            try day.read(run, through: 60)
        }
        for moment in [60.0, 61] {
            try await page.read(at: moment)
            #expect(page.books == 2)
            #expect(page.stretches.map(\.from) == (next == .sampling ? [Clock.at(20)] : []))
            try await Self.expectAsOpenedNow(page, over: store, at: moment)
        }
        // A source that is told of each connection has missed none of them, and no longer looks at intervals.
        let coverage = Self.coverage(page)
        #expect(coverage.mayHaveMissed == (next == .sampling))
        #expect(coverage.notes(of: page.bursts, context: Status.context).isEmpty == (next != .sampling))
    }

    /// The same while the store still clears where browsers connected, as at every start: the day is told without its
    /// connections, in a book of its own.
    @Test func `a run of the evening before goes too while the connections are not read`() async throws {
        var day = MadeDay()
        let evening = try day.open(at: -600)
        try day.read(evening, through: -50)
        day.startAgain()
        let store = DayStore(day)
        await store.close(.clearing(.underWay))
        var page = DayPage(over: store)
        try await page.read(at: 10)
        #expect(page.stretches.map(\.to) == [nil])
        try await store.change { day in
            try day.gap(-50, 20)
            try day.end(evening, at: -50)
            _ = try day.open(at: 20)
        }
        for moment in [60.0, 61] {
            let telling = try await page.read(at: moment)
            #expect(telling.closed == .clearing && page.books == 2)
            #expect(page.stretches.map(\.from) == [Clock.at(20)])
        }
    }

    /// Before midnight and after it are one run. One that was read into the day is of it, whatever becomes of it.
    @Test func `a run that goes on over midnight is told once, and again when it is over`() async throws {
        var day = MadeDay()
        let run = try day.open(at: -600)
        try day.read(run, through: -5)
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 1)
        for through in [0.0, 5, 100] {
            try await store.change { try $0.read(run, through: through) }
            try await page.read(at: through)
        }
        #expect(page.stretches.map(\.to) == [nil])
        try await store.change { try $0.end(run, at: 100) }
        try await page.read(at: 160)
        #expect(page.stretches.map(\.to) == [Clock.at(100)] && page.books == 1)
    }

    /// The last moment that was read is midnight itself, so the store has the run among the day's.
    @Test func `a run that was over as the day began takes nothing back`() async throws {
        var day = MadeDay()
        let run = try day.open(at: -600)
        try day.read(run, through: -5)
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 1)
        try await store.change { try $0.end(run, at: 0) }
        try await page.read(at: 60)
        #expect(page.stretches.map(\.to) == [Clock.start] && page.books == 1)
    }

    // MARK: - A connection

    /// The look that found it gone was before midnight, and was stored after the page had asked.
    @Test func `a connection that was over before the day is not left on the page`() async throws {
        var day = MadeDay()
        let run = try day.open(at: -600)
        try day.add(1, in: run, at: -300)
        try day.add(2, by: .program(2), to: .address(2), in: run, at: -300)
        try day.read(run, through: -5)
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 1)
        #expect(page.records(of: 1).allSatisfy { $0.end == nil } && page.records(of: 1).count == 2)

        try await store.change { day in
            try day.end(1, lastSeen: -5, at: -1)
            try day.read(run, through: 4)
        }
        for moment in [5.0, 6] {
            try await page.read(at: moment)
            #expect(page.records(of: 1).isEmpty && page.records(of: 2).last?.lastSeen == Clock.at(4))
            #expect(page.books == 2 && page.latest?.unreadable == 0)
            try await Self.expectAsOpenedNow(page, over: store, at: moment)
        }
    }

    /// It was seen first after the last moment read, so the page has not heard of it.
    @Test func `one that waited and was over before the day is never told`() async throws {
        var day = MadeDay()
        let run = try day.open(at: -600)
        try day.add(1, in: run, at: -3)
        try day.read(run, through: -5, look: -3)
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 1)
        #expect(page.records.isEmpty)
        try await store.change { day in
            try day.end(1, lastSeen: -3, at: -1)
            try day.read(run, through: 4)
        }
        try await page.read(at: 5)
        #expect(page.records.isEmpty && page.books == 1 && page.latest?.unreadable == 0)
        try await Self.expectAsOpenedNow(page, over: store, at: 5)
    }

    /// Of the day is what was open in it, however short, and what was open when a gap began that reaches into it.
    @Test(arguments: [(-5.0, 0.0, false), (-5, 20, true)])
    func `a connection that was over in the day is told with its end`(
        lastSeen: Double, end: Double, isInsideGap: Bool
    ) async throws {
        var day = MadeDay()
        let run = try day.open(at: -600)
        try day.add(1, in: run, at: -300)
        try day.read(run, through: -5)
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 1)
        try await store.change { day in
            if isInsideGap {
                try day.gap(-5, 20)
            }
            try day.end(1, lastSeen: lastSeen, at: end, isInsideGap: isInsideGap)
            try day.read(run, through: 25)
        }
        try await page.read(at: 25)
        #expect(page.books == 1 && page.records(of: 1).last?.end?.time == Clock.at(end))
        try await Self.expectAsOpenedNow(page, over: store, at: 25)
    }

    // MARK: - A gap

    /// The Mac slept over midnight, and Sight was gone just after the look that ended the sleep. While the run is not
    /// known to be over nothing says that Sight was not running. The time until it started again is the same gap, so
    /// the day begins again by that.
    @Test func `a gap is told by what is known of the run around it now`() async throws {
        var day = MadeDay()
        let evening = try day.open(at: -600)
        try day.read(evening, through: -50)
        try day.gap(-50, 10)
        day.startAgain()
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 12)
        #expect(page.gaps.map(\.reason) == [.unknown(.notReported)])
        try await store.change { day in
            day.gaps = []
            try day.gap(-50, 30)
            try day.end(evening, at: -50)
            let run = try day.open(at: 30)
            try day.read(run, through: 60)
        }
        try await page.read(at: 60)
        #expect(page.gaps.map(\.reason) == [.known(.notRunning)] && page.books == 2)
        try await Self.expectAsOpenedNow(page, over: store, at: 60)
    }
}
