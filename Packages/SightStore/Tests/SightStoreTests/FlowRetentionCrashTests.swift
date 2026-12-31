// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
@testable import SightStore
import Testing

/// The day's deletions cut off by a crash: every step is there whole or not at all, no row names nothing, and the next
/// start ends where a run that was not cut off did (store.md §15.11).
struct FlowRetentionCrashTests {
    private static let day = FlowStoreFixture.day

    /// Cuts the log at many points of a day's work, and opens each copy.
    @Test func `a day's work cut off leaves whole steps, and the next start ends as if it had not been`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await Self.fill(fixture)
        // A Friday, after a Wednesday: the weekly part is due.
        let time = 371 * Self.day + 3600
        try await fixture.runDay(at: time - 2 * Self.day)
        let url = fixture.flows.database.url
        _ = try await fixture.flows.pool.writeWithoutTransaction { connection in
            try connection.execute(sql: "PRAGMA wal_autocheckpoint = 0")
            return try connection.checkpoint(.truncate)
        }
        try await fixture.runDay(at: time)
        let whole = try await fixture.contents()
        let end = try CrashTests.walSize(url)

        let copies = try TemporaryFolder()
        var reached: Set<[Int]> = []
        for part in 0 ... 40 {
            let copy = try CrashTests.copy(url, walLength: end * part / 40, to: copies, name: "cut-\(part).sqlite")
            let database = try await SightDatabase.open(at: copy)
            try await reached.insert(Self.look(at: database, "part \(part)"))
            let again = FlowStoreFixture(
                flows: fixture.flows, store: FlowStore(database: database), looks: fixture.looks, exact: fixture.exact
            )
            try await again.store.scrubFarEnds(of: Made.unrelated)
            try await again.runDay(at: time)
            try await Self.compare(database, with: whole, "part \(part)")
            database.close()
        }
        #expect(reached.count >= 8, "most of the steps were cut into: \(reached.count)")
    }

    /// A process that runs the jobs day after day is killed at random moments, over and over, on one database. It is
    /// the app's own way through them, with a connection of its own for the weekly part.
    @Test(.timeLimit(.minutes(25)))
    func `a process killed at its jobs leaves whole steps, and what is left is done as if it had not been`(
    ) async throws {
        let seed = ProcessInfo.processInfo.environment["SIGHT_CRASH_SEED"].flatMap(UInt64.init) ?? UInt64
            .random(in: 1 ... .max)
        var random = SeededGenerator(state: seed)
        let fixture = try await FlowStoreFixture.make()
        try await Self.fillDays(fixture)
        let url = fixture.flows.database.url
        let folder = try TemporaryFolder()
        let copy = try CrashTests.copy(url, walLength: CrashTests.walSize(url), to: folder, name: "killed.sqlite")
        let (first, last) = (366, 366 + Self.daysFilled)
        for day in first ... last {
            try await fixture.runDay(at: Double(day) * Self.day)
        }
        let whole = try await fixture.contents()

        let start = Made.minute
        var next = Int64(first)
        for round in 0 ..< 6 {
            // The last kill comes when all is done or nearly so.
            let progress = min(Int64(last), next + Int64.random(in: 0 ... 9, using: &random))
            _ = try await CrashTests.runAndKill(
                CrashTests.writer(),
                [
                    copy.path(percentEncoded: false), "jobs", String(start + next * 86400),
                    String(start + Int64(last) * 86400),
                ],
                past: start + progress * 86400, after: .microseconds(Int.random(in: 0 ... 60000, using: &random))
            )
            let database = try await SightDatabase.open(at: copy)
            let context = Comment("seed \(seed) (SIGHT_CRASH_SEED repeats the delays), round \(round)")
            _ = try await Self.look(at: database, context)
            let done = try await FlowStoreFixture.rows("SELECT retained_on FROM flow_progress", in: database)
            next = try (#require(Int64(done[0][0])) - start) / 86400
            #expect(next >= progress, "what the process said was done is; \(context)")
            database.close()
        }

        let database = try await SightDatabase.open(at: copy)
        let again = FlowStoreFixture(
            flows: fixture.flows, store: FlowStore(database: database), looks: fixture.looks, exact: fixture.exact
        )
        try await again.store.scrubFarEnds(of: Made.unrelated)
        for day in next ... Int64(last) {
            try await again.runDay(at: Double(day) * Self.day)
        }
        try await Self.compare(database, with: whole, "seed \(seed)")
        database.close()
    }

    // MARK: - What is compared

    /// Holds a database that was cut off to being whole, and gives how many rows each of its tables has.
    private static func look(at database: SightDatabase, _ context: Comment) async throws -> [Int] {
        let (rows, broken, integrity) = try await database.pool.read { connection in
            try (
                FlowRows.tables.map { try Int.fetchOne(connection, sql: "SELECT count(*) FROM \($0)") ?? 0 },
                Row.fetchAll(connection, sql: "PRAGMA foreign_key_check").count,
                String.fetchAll(connection, sql: "PRAGMA integrity_check")
            )
        }
        #expect(broken == 0 && integrity == ["ok"], context)
        return rows
    }

    private static func compare(
        _ database: SightDatabase,
        with whole: [String: [[String]]],
        _ context: String
    ) async throws {
        for table in FlowRows.tables {
            let rows = try await FlowStoreFixture.rows("SELECT * FROM \(table)", in: database)
            #expect(rows == whole[table], "\(table), \(context)")
        }
    }

    // MARK: - What is too old

    /// Something of every kind that is not too old on day 369 and is on day 371, and something beside it that never is.
    /// A year before is day 6, and thirty days before day 341.
    private static func fill(_ fixture: FlowStoreFixture) async throws {
        let (yearAgo, monthAgo) = (5 * day, 340 * day)
        try await fixture.store.write(FlowBatch(sessions: [
            session(3000, at: yearAgo, agent: "old-agent"), session(3001, at: monthAgo),
        ]))
        try await fixture.observe(minutes: 7200 ..< 10200)
        try await fixture.flows.pool.write { connection in
            for start in [yearAgo, monthAgo] {
                try FlowRows.write("flow_gap", FlowRows.gap.merging(FlowRows.columns([
                    "start": FlowRows.start + start, "finish": FlowRows.start + start + 60,
                ])) { $1 }, in: connection)
            }
        }
        for (first, count) in [(yearAgo, 300), (monthAgo, 3000), (360 * day, 50)] {
            try await open(count, at: first, in: fixture)
        }
    }

    private static let daysFilled = 40

    /// For each day of forty something that is a year old by then, and connections that are thirty days old.
    private static func fillDays(_ fixture: FlowStoreFixture) async throws {
        try await fixture.observe(minutes: 0 ..< Int64(daysFilled * 1440))
        for number in 0 ..< daysFilled {
            let (yearAgo, monthAgo) = (Double(number) * day, Double(335 + number) * day)
            try await fixture.store.write(FlowBatch(sessions: [
                session(Int32(3000 + number), at: yearAgo, agent: "agent-\(number)"),
                session(Int32(4000 + number), at: monthAgo),
            ]))
            try await open(20, at: yearAgo, in: fixture)
            try await open(300, at: monthAgo, in: fixture)
        }
        try await fixture.rollOnly()
    }

    private static func session(_ pid: Int32, at second: Double, agent: String = "example-agent") throws
        -> FlowSession
    {
        try MadeSession(
            root: Made.root(pid, agent: agent), hostName: .known(ObservedString("Terminal")), firstSeen: second,
            end: (second + 50, second + 60)
        ).session()
    }

    /// Connections of seven apps that are only there on one day, each of a process of its own.
    private static func open(_ count: Int, at first: Double, in fixture: FlowStoreFixture) async throws {
        try await fixture.open((0 ..< count).map { number in
            let name = "App \(Int(first / day))-\(number % 7)"
            let app = try Made.app(named: name, Int32(first / day) * 10000 + Int32(number))
            let second = first + Double(number)
            var flow = try MadeFlow.seen(1, at: second, to: UInt8(number % 200), app).ended(at: second + 1)
            flow.identifier = Made.id(Int(first) + number)
            return flow
        })
    }
}
