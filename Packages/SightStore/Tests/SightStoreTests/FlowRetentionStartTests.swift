// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import Testing

/// What a store holds where Sight is started often or for a short time, and what becomes of what it stored under a
/// wrong clock (store.md §15.11). Each figure that the documents give for one is worked out here.
///
/// Each life begins with forty days on which Sight ran and the clock was right. The last work of them measured ages
/// from 39.875 days, and the connections of the days 10 to 39 are left.
struct FlowRetentionStartTests {
    private static let day = FlowStoreFixture.day
    private static let year = 365.0

    private static func lived() async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.live(LivedRun.each(0 ... 39))
        #expect(try await fixture.daysStored() == Array(10 ... 39))
        return fixture
    }

    // MARK: - Short runs

    /// The jobs are not to be called while the clock may still be put right, for the first quarter of an hour.
    @Test func `nothing goes where Sight never runs for a quarter of an hour`() async throws {
        let fixture = try await Self.lived()
        for day in 40 ... 240 {
            // A minute before the time of the day's connection.
            let run = try await fixture.start(at: Double(day) + (LivedRun.made - 60) / Self.day, minutes: 14)
            try await fixture.store(connectionAt: Double(day) * Self.day + LivedRun.made, of: run)
        }
        #expect(try await fixture.daysStored() == Array(10 ... 240), "the oldest is 230 days old")
        try await fixture.start(at: 241, minutes: 16)
        #expect(try await fixture.daysStored() == Array(211 ... 240), "and here it is 30")
    }

    // MARK: - Many starts under a wrong clock

    /// However often a day's work begins, it moves the time ages are measured from once.
    @Test func `work that is cut off again and again takes two days in all`() async throws {
        let fixture = try await Self.lived()
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: """
            CREATE TRIGGER fails BEFORE DELETE ON flow BEGIN SELECT RAISE(ABORT, 'made up'); END
            """)
        }
        for number in 0 ..< 16 {
            await #expect(throws: FlowSinkError.self) {
                try await fixture.start(at: 40 + Self.year + Double(number) / 72)
            }
            #expect(try await fixture.reference() == 41.875 * Self.day, "start \(number)")
        }
        #expect(try await fixture.daysStored() == Array(10 ... 39))
        try await fixture.flows.pool.write { try $0.execute(sql: "DROP TRIGGER fails") }

        try await fixture.start(at: 40.3 + Self.year)
        #expect(try await fixture.daysStored() == Array(12 ... 39), "the work that ends takes no more")
        try await fixture.start(at: 41 + Self.year)
        #expect(try await fixture.daysStored() == Array(14 ... 39), "and the next takes two again")
    }

    /// Work that was cut off under a right clock holds nothing back either.
    @Test func `work begun again goes on from what Sight's runs vouch for`() async throws {
        let fixture = try await Self.lived()
        let fails = "CREATE TRIGGER fails BEFORE DELETE ON flow BEGIN SELECT RAISE(ABORT, 'made up'); END"
        for day in 40 ... 60 {
            try await fixture.flows.pool.write { try $0.execute(sql: fails) }
            await #expect(throws: FlowSinkError.self) { try await fixture.start(at: Double(day) + 0.5) }
            try await fixture.flows.pool.write { try $0.execute(sql: "DROP TRIGGER fails") }
        }
        try await fixture.start(at: 60.7)
        #expect(try await fixture.daysStored() == Array(31 ... 39))
    }

    /// The day of each work is then another than the last one's.
    @Test func `one that is far ahead and right in turn takes two days each time`() async throws {
        let fixture = try await Self.lived()
        for turn in 1 ... 15 {
            let hours = Double(turn) / 40
            for shown in [40 + Self.year + hours, 40 + hours + 0.012] {
                try await fixture.start(at: shown)
                let reached = try await fixture.reference() / Self.day
                #expect(abs(reached - 39.875 - Double(2 * turn)) < 0.001, "turn \(turn)")
            }
        }
        #expect(try await fixture.daysStored().isEmpty)
    }

    /// The clock is never right in between, nor does it show four weeks going by.
    @Test func `one set to another day before each start takes two days each time`() async throws {
        let fixture = try await Self.lived()
        for start in 0 ..< 8 {
            try await fixture.start(at: 40 + Self.year + Double(start) * 1.01)
        }
        let reached = try await fixture.reference() / Self.day
        #expect(abs(reached - 55.875) < 0.001)
        #expect(try await fixture.daysStored() == Array(26 ... 39))
    }

    /// The first of them began four weeks ago by the clock of the second.
    @Test func `two starts within an hour can take everything`() async throws {
        let fixture = try await Self.lived()
        try await fixture.start(at: 40 + Self.year)
        #expect(try await fixture.daysStored() == Array(12 ... 39))
        try await fixture.start(at: 40 + Self.year + 28 + 0.03)
        #expect(try await fixture.daysStored().isEmpty)
    }

    // MARK: - What is stored under one

    /// How many days ahead a clock was on day 40, and on which day the connection of that day went.
    @Test(arguments: [(-31, 40), (-20, 50), (-5, 65), (365, 435)])
    func `what is stored under a wrong clock keeps its wrong time`(ahead: Int, gone: Int) async throws {
        let fixture = try await Self.lived()
        let left = "SELECT count(*) FROM flow WHERE CAST(first_seen - \(FlowRows.start) AS INTEGER) % 86400 = 3060"
        var day = 40
        try await fixture.live(LivedRun.each([day], ahead: ahead))
        while try await fixture.number(left) > 0, day < 500 {
            day += 1
            try await fixture.live(LivedRun.each([day]))
        }
        #expect(day == gone)
    }

    /// The time ages are measured from stands still meanwhile.
    @Test func `while the clock is behind what is older stays longer`() async throws {
        let fixture = try await Self.lived()
        let left = try await fixture.live(LivedRun.each(40 ... 68, ahead: -60))
        #expect(left.last?.oldest.rounded() == 59)
        let after = try await fixture.live(LivedRun.each([69]))
        #expect(after.last?.stored == Array(12 ... 39) + [69])
        let later = try await fixture.live(LivedRun.each(70 ... 90))
        #expect(later[12].stored.first == 38)
        #expect(later[13].stored.first == 69, "the fifteenth day's work with the clock right takes the last of them")
    }
}

private extension FlowStoreFixture {
    /// Starts Sight when the clock shows a time, in days, and has it run for some minutes. The jobs are called a
    /// quarter of an hour after the start, as the app is to call them, and never where Sight does not run that long.
    @discardableResult
    func start(at shown: Double, minutes: Double = 16) async throws -> FlowRunID {
        try await endRuns()
        let next = FlowStore(database: flows.database)
        try await next.scrubFarEnds(of: Made.unrelated)
        let run = try FlowRun(
            capabilities: .contentFilter(watchOnly: true),
            started: Made.time(shown * Self.day),
            streamOffset: 0,
            offsetSettled: true
        )
        let id = try await next.openRun(run)
        let end = Made.time(shown * Self.day + minutes * 60)
        try await next.write(FlowBatch(runs: [
            FlowRunProgress(run: id, of: run, readThrough: end, latestLook: nil, ended: nil),
        ]))
        if minutes * 60 >= ClockGuard.followWindow {
            let started = FlowStoreFixture(flows: flows, store: next, looks: looks, exact: exact)
            try await started.runDay(at: shown * Self.day + ClockGuard.followWindow)
        }
        return id
    }
}
