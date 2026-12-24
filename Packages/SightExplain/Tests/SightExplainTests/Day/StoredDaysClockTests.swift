// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// A day whose stored times are off: it is told by the Mac's clock.
@Suite(.timeLimit(.minutes(20)))
struct StoredDaysClockTests {
    /// A day as the Mac's clock had it, stored by a clock that is so many seconds behind that one. At its midnight a
    /// connection is open, one that ended before it is not of the day, and one that ended after it is.
    private static func made(storedBehind ahead: Double, erased: Double? = nil) throws -> MadeDay {
        var day = MadeDay()
        day.clockAhead = ahead
        day.erased = erased.map { $0 - ahead }
        let before = try day.open(at: -7300 - ahead)
        try day.add(1, in: before, at: -7200 - ahead)
        try day.end(1, lastSeen: -7100 - ahead, at: -7090 - ahead)
        try day.add(2, by: .program(2), to: .address(2), in: before, at: -200 - ahead)
        try day.end(2, lastSeen: 30 - ahead, at: 40 - ahead)
        try day.add(3, by: .program(3), to: .address(3), in: before, at: -100 - ahead)
        try day.end(3, lastSeen: 50 - ahead, at: 55 - ahead)
        try day.end(before, at: 55 - ahead)
        try day.gap(55 - ahead, 60 - ahead)
        let run = try day.open(at: 60 - ahead)
        try day.add(4, to: .address(4), in: run, at: 70 - ahead)
        try day.add(5, by: .browser, to: .notKept, in: run, at: 80 - ahead)
        try day.read(run, through: 100 - ahead)
        return day
    }

    /// Everything a page is told of a day that is stored an hour off is what it is told of the same day stored right.
    @Test(arguments: [3600.0, -3600], [nil, 65.0])
    func `a day that is stored an hour off is told as the person's clock has it`(
        _ ahead: Double,
        _ erased: Double?
    ) async throws {
        var page = try DayPage(over: DayStore(Self.made(storedBehind: ahead, erased: erased)), partSize: 2)
        var right = try DayPage(over: DayStore(Self.made(storedBehind: 0, erased: erased)), partSize: 2)
        try await page.read(at: 100)
        try await right.read(at: 100)
        #expect(!right.records.isEmpty && page.records == right.records)
        #expect(page.gaps == right.gaps)
        #expect(page.inputs.compactMap(\.stretch) == right.inputs.compactMap(\.stretch))
        #expect(page.readThrough == 100 && right.readThrough == 100)
        #expect(page.position?.book.start == Clock.at(erased ?? 0))
        #expect(page.position?.book.beganAtErase == (erased != nil))
        #expect(page.ledger(at: 100) == right.ledger(at: 100))
        // The day goes on, and is not told again.
        try await page.read(at: 160)
        #expect(page.books == 1)
    }

    /// A page that opens just after midnight has a day of its own, also where the store has not come to midnight yet.
    @Test func `the day is the person's, and not the store's`() async throws {
        var day = MadeDay()
        day.clockAhead = 3600
        let run = try day.open(at: -3600 - 500)
        try day.add(1, in: run, at: -3600 - 400)
        try day.end(1, lastSeen: -3600 - 300, at: -3600 - 290)
        try day.add(2, to: .address(2), in: run, at: -3600 + 20)
        try day.read(run, through: -3600 + 60)
        var page = DayPage(over: DayStore(day))
        try await page.read(at: 60)
        #expect(Set(page.records.map(\.id)) == [MadeDay.id(2)])
        #expect(page.records.map(\.firstSeen) == [Clock.at(20), Clock.at(20)])
        #expect(page.readThrough == 60)
    }

    @Test(arguments: [3600.0, -3600])
    func `the time before the first run begins at the person's midnight`(_ ahead: Double) async throws {
        var day = MadeDay()
        day.clockAhead = ahead
        try day.read(day.open(at: 2000 - ahead), through: 2100 - ahead)
        var page = DayPage(over: DayStore(day))
        try await page.read(at: 2100)
        #expect(page.gaps.map(\.from) == [Clock.start])
        #expect(page.gaps.map(\.to) == [Clock.at(2000)])
    }

    @Test func `a day begins again when its clock is another, and not when it drifts`() async throws {
        let store = try DayStore(Self.made(storedBehind: 0))
        var page = DayPage(over: store)
        try await page.read(at: 100)
        for ahead in [1.5, -2, 0.4] {
            await store.change { $0.clockAhead = ahead }
            try await page.read(at: 100)
            #expect(page.books == 1 && page.readThrough == 100)
        }
        await store.change { $0.clockAhead = 3600 }
        try await page.read(at: 100)
        #expect(page.books == 2 && page.readThrough == 3700)
        // Drifting from there keeps the book too.
        await store.change { $0.clockAhead = 3601.7 }
        try await page.read(at: 100)
        #expect(page.books == 2 && page.readThrough == 3700)
        await store.change { $0.clockAhead = 0.5 }
        try await page.read(at: 100)
        #expect(page.books == 3 && page.readThrough == 100)
    }

    /// The clock is put right between two parts of the first read: what was read is of another day.
    @Test func `a clock that is put right while a day is read begins it again`() async throws {
        let store = try DayStore(Self.made(storedBehind: 3600))
        await store.afterNextPart { day in
            day = try Self.made(storedBehind: 0)
        }
        var page = DayPage(over: store, partSize: 1)
        try await page.read(at: 100)
        var right = try DayPage(over: DayStore(Self.made(storedBehind: 0)))
        try await right.read(at: 100)
        #expect(page.ledger(at: 100) == right.ledger(at: 100))
        #expect(page.readThrough == 100)
    }

    /// While the past connections are closed, the day still has when Sight looked and when not.
    @Test func `a day without its connections goes by the Mac's clock too`() async throws {
        let store = try DayStore(Self.made(storedBehind: 3600))
        await store.close(.clearing(.underWay))
        var page = DayPage(over: store)
        try await page.read(at: 100)
        #expect(page.gaps.map(\.from) == [Clock.at(55)])
        #expect(page.gaps.map(\.to) == [Clock.at(60)])
        await store.change { $0.clockAhead = 0 }
        try await page.read(at: 100)
        #expect(page.books == 2)
    }

    // MARK: - The difference

    /// What the store gives, and what a new book goes by.
    private static let differences: [(given: Double, then: Double)] = [
        (0, 0), (2, 0), (-2, 0), (2.6, 3), (-3600.4, -3600), (.infinity, 0), (.nan, 0), (4e9, 0),
    ]

    /// The same for a book that goes by an hour already.
    private static let changes: [(given: Double, then: Double)] = [
        (3601, 3600), (3598, 3600), (3602.6, 3603), (3597, 3597), (1, 1), (0, 0), (-.infinity, 0),
    ]

    @Test func `a difference is a whole number of seconds, and a small change of it is none`() {
        let hour = DayClock(3600)
        let clocks = Self.differences.map { (DayClock($0.given), $0) }
            + Self.changes.map { (DayClock($0.given, keeping: hour), $0) }
        let time = Date(timeIntervalSince1970: 1_796_774_400.123_456)
        for (clock, row) in clocks {
            #expect(clock.ahead == row.then, "the store gave \(row.given)")
            #expect(clock.shown(time) == time + row.then)
            #expect(clock.stored(clock.shown(time)) == time)
        }
    }
}

private extension BurstGrouper.Input {
    var stretch: LookedOnly? {
        guard case let .lookedOnly(stretch) = self else { return nil }
        return stretch
    }
}
