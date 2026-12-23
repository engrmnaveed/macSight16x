// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
@testable import SightStore
import Testing

/// The time ages are measured from, under clocks that are wrong and after Sight was off (store.md §15.11).
struct FlowRetentionReferenceTests {
    private static let day = FlowStoreFixture.day

    /// What a day leaves: how many connections are stored, how many days ago the oldest was first seen, and how many
    /// days the time ages are measured from is behind the day's work.
    private struct Left {
        let day: Int
        let connections: Int
        let oldest: Int
        let behind: Double
    }

    /// Lives through some days: each has one short connection of its own in its first hour, and the day's work twenty
    /// hours after it.
    private static func live(_ fixture: FlowStoreFixture, _ days: ClosedRange<Int>) async throws -> [Left] {
        var left: [Left] = []
        for day in days {
            let start = Double(day) * Self.day + 3000
            var flow = try MadeFlow.seen(1, at: start, to: UInt8(abs(day) % 200)).ended(at: start + 1)
            flow.identifier = Made.id(100_000 + day)
            try await fixture.open([flow])
            let time = start + 72000
            try await fixture.runDay(at: time)
            let oldest = try await fixture.number("SELECT min(first_seen) FROM flow WHERE end_time IS NOT NULL")
            let reference = try await fixture.reference()
            try await left.append(Left(
                day: day,
                connections: fixture.number("SELECT count(*) FROM flow WHERE end_time IS NOT NULL"),
                oldest: day - Int((Double(oldest) - FlowRows.start) / Self.day),
                behind: (time - reference) / Self.day
            ))
        }
        return left
    }

    // MARK: - Behind

    /// At two days a day it would gain one a day, and nothing would go for as many days as the clock was behind.
    @Test(arguments: [false, true])
    func `a first day's work under a clock far behind holds nothing back`(isAfterErase: Bool) async throws {
        var fixture = try await FlowStoreFixture.make()
        if isAfterErase {
            _ = try await Self.live(fixture, 0 ... 3)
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
        for left in try await Self.live(fixture, 5 ... 60) {
            #expect(left.connections == min(left.day - 4, 30), "day \(left.day)")
            #expect(left.day < 8 || left.behind == 0, "day \(left.day)")
        }
    }

    @Test func `days stored under a clock far behind go, two of them a day, and then nothing is behind`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let first = -25 * 365
        _ = try await Self.live(fixture, first ... first + 9)
        let left = try await Self.live(fixture, 0 ... 60)
        let right = try #require(left.first { $0.behind == 0 })
        #expect(right.day < 30, "before anything new is old enough to go")
        #expect(left.last?.connections == 30)
        #expect(try await fixture.number("SELECT count(*) FROM flow_hour WHERE hour < \(FlowRows.minute)") == 0)
    }

    /// How many days Sight was off after forty, and how many days ago the oldest that came after it ever was.
    @Test(arguments: [(3, 29), (20, 29), (60, 29), (365, 38)])
    func `after a while off what is new is kept hardly longer`(days: Int, longest: Int) async throws {
        let fixture = try await FlowStoreFixture.make()
        _ = try await Self.live(fixture, 0 ... 40)
        let start = 40 + days
        let left = try await Self.live(fixture, start ... start + 100)
        #expect(left.filter { $0.day - $0.oldest >= start }.map(\.oldest).max() == longest)
        #expect(left.last?.connections == 30)
    }

    // MARK: - Ahead

    /// The day before says no such thing, and then no connection does.
    @Test(arguments: [1, 5])
    func `a clock far ahead for some days takes no more than two days a day`(wrong: Int) async throws {
        let fixture = try await FlowStoreFixture.make()
        _ = try await Self.live(fixture, 0 ... 10)
        for day in 375 ..< 375 + wrong {
            try await fixture.runDay(at: Double(day) * Self.day)
        }
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 11)
        for left in try await Self.live(fixture, 11 ... 60) {
            #expect(left.connections == min(left.day + 1, 30), "day \(left.day)")
        }
    }

    /// The first such day is not believed, though connections were stored in it.
    @Test func `one far ahead that stores connections too takes two days a day from the third on`() async throws {
        let fixture = try await FlowStoreFixture.make()
        _ = try await Self.live(fixture, 0 ... 10)
        let before = try await fixture.reference()
        let left = try await Self.live(fixture, 375 ... 378)
        #expect(left.map(\.connections) == [12, 13, 12, 11])
        // The second day takes it to the thirtieth day after the oldest connection, by which that one stays.
        let oldest = 30 * Self.day + 3000
        let moved = left.map { Double($0.day) * Self.day + 75000 - $0.behind * Self.day }
        #expect(moved == [before + 2 * Self.day, oldest, oldest + 2 * Self.day, oldest + 4 * Self.day])
    }

    // MARK: - What it waits for

    /// One old thing that is stored.
    enum Oldest: String, CaseIterable {
        case connection = "flow"
        case minute = "flow_minute"
        case hour = "flow_hour"
        case contact
        case coverage = "flow_coverage"
        case gap = "flow_gap"
        case run = "flow_run"
        case session
        case sessionDetails

        /// How many of it there are.
        fileprivate var count: String {
            switch self {
            case .connection, .minute, .hour, .contact: "SELECT count(*) FROM \(rawValue) WHERE actor = 1"
            case .coverage, .gap, .session: "SELECT count(*) FROM \(rawValue)"
            case .run: "SELECT count(*) FROM flow_run WHERE ended IS NOT NULL"
            case .sessionDetails: "SELECT count(*) FROM session WHERE project_path IS NOT NULL"
            }
        }

        /// Until when nothing of it is too old.
        fileprivate var until: Double {
            let day = FlowStoreFixture.day
            return switch self {
            case .connection: 60 + 30 * day
            case .minute: 60 + 31 * day
            case .hour, .coverage: 365 * day
            case .contact: 90 + 30 * day
            case .sessionDetails: 200 + 30 * day
            case .gap, .run, .session: 200 + 365 * day
            }
        }

        /// Stores it, and nothing else that grows old.
        fileprivate func plant(in fixture: FlowStoreFixture) async throws {
            switch self {
            case .connection, .minute, .hour, .contact:
                var flow = try MadeFlow.seen(1, at: 60).ended(at: 200)
                flow.lastSeen = 90
                try await fixture.open([flow])
                try await fixture.rollOnly()
                try await fixture.leaveOnly(rawValue)
            case .coverage: try await fixture.observe(minutes: 0 ..< 2)
            case .gap:
                try await fixture.flows.pool.write { connection in
                    try FlowRows.write("flow_gap", FlowRows.gap.merging(FlowRows.columns([
                        "start": FlowRows.start, "finish": FlowRows.start + 200,
                    ])) { $1 }, in: connection)
                }
            case .run:
                let run = try FlowRunProgress(
                    run: fixture.exact,
                    of: FlowStoreFixture.exactRun,
                    readThrough: Made.time(200),
                    latestLook: nil,
                    ended: Made.time(200)
                )
                try await fixture.store.write(FlowBatch(runs: [run]))
            case .session, .sessionDetails:
                let project = try FlowProject(id: nil, path: ObservedString("/Users/example/example"))
                let details: FlowSessionFact<FlowProject> = self == .session ? .absent : .known(project)
                let session = try MadeSession(project: details, end: (50, 200)).session()
                try await fixture.store.write(FlowBatch(sessions: [session]))
            }
        }
    }

    /// A day's work moves it far only as far as deletes nothing. From the next day on that thing goes.
    @Test(arguments: Oldest.allCases)
    func `it moves far no further than to where something would be too old`(oldest: Oldest) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await oldest.plant(in: fixture)
        let planted = try await fixture.number(oldest.count)
        #expect(planted > 0)
        let other = try Made.app(named: "Other", 5000)
        try await fixture.open([MadeFlow.seen(2, at: 2000 * Self.day + 500, to: 2, other)])
        try await fixture.pretend(reference: -5 * Self.day, lastDay: 2000)
        try await fixture.runDay(at: 2001 * Self.day)
        #expect(try await fixture.reference() == oldest.until)
        #expect(try await fixture.number(oldest.count) == planted)
        // Runs and sessions are looked at once a week.
        for day in 2002 ... 2009 {
            try await fixture.runDay(at: Double(day) * Self.day)
        }
        #expect(try await fixture.number(oldest.count) == 0)
    }

    /// The day last done and the newest connection, or that there is none, and how far they let it move, in days.
    struct Bounds: Sendable {
        let lastDay: Int?
        let newest: Double?
        let reference: Double
    }

    @Test(arguments: [
        Bounds(lastDay: 2000, newest: 2000.5, reference: 2000), Bounds(lastDay: 2000, newest: 2002, reference: 2000),
        Bounds(lastDay: 2000, newest: 1990.5, reference: 1990.5), Bounds(lastDay: 2000, newest: nil, reference: -3),
        Bounds(lastDay: nil, newest: 2000.5, reference: -3), Bounds(lastDay: -4, newest: 2000.5, reference: -3),
        Bounds(lastDay: 2000, newest: -4, reference: -3),
    ])
    func `it moves far no further than the day last done and the newest connection`(bounds: Bounds) async throws {
        let fixture = try await FlowStoreFixture.make()
        if let newest = bounds.newest {
            // It is open, and so is one much older. Neither they nor their contacts are ever too old.
            try await fixture.open([
                MadeFlow.seen(1, at: -100 * Self.day), MadeFlow.seen(2, at: newest * Self.day, to: 2),
            ])
            try await fixture.rollOnly()
            try await fixture.flows.pool.write { connection in
                try connection.execute(sql: "DELETE FROM flow_minute; DELETE FROM flow_hour")
            }
        }
        try await fixture.pretend(reference: -5 * Self.day, lastDay: bounds.lastDay)
        try await fixture.retention { try $0.save(reference: Made.time(2001 * Self.day).stored) }
        #expect(try await fixture.reference() == bounds.reference * Self.day)
    }
}

private extension FlowStoreFixture {
    /// The time ages are measured from, in seconds after the hour.
    func reference() async throws -> Double {
        let stored = try await flows.pool.read {
            try Double.fetchOne($0, sql: "SELECT retention_reference FROM flow_progress")
        }
        return try #require(stored) - FlowRows.start
    }

    /// Has the store take ages to have been measured from a time, and the work of a day to have been done last.
    func pretend(reference: Double, lastDay: Int?) async throws {
        try await measureAges(from: reference)
        try await flows.pool.write { connection in
            try connection.execute(
                sql: "UPDATE flow_progress SET retained_on = ?",
                arguments: [lastDay.map { FlowRows.minute + $0 * 86400 }]
            )
        }
    }

    /// Of connections, minutes, hours and contacts, leaves one table's rows.
    func leaveOnly(_ table: String) async throws {
        try await flows.pool.write { connection in
            for other in ["flow", "flow_minute", "flow_hour", "contact"] where other != table {
                try connection.execute(sql: "DELETE FROM \(other)")
            }
        }
    }
}
