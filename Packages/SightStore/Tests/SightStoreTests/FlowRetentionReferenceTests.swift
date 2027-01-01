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

    /// The return to the right clock takes back the word of the first spell ahead, even if that row is lost.
    @Test(arguments: [
        "source = 'bad'", "source = 99", "started = 'bad'", "started = -1e999",
        "read_through = NULL", "read_through = 1e999", "read_through = 40 * 86400",
    ])
    func `damage between two spells ahead cannot give the first its word back`(_ damage: String) throws {
        let database = try DatabaseQueue()
        try database.write { connection in
            try connection.execute(sql: """
            CREATE TABLE flow_run (id INTEGER PRIMARY KEY, source, started, read_through);
            INSERT INTO flow_run (source, started, read_through) VALUES
              (0, 0, 40 * 86400), (0, 340 * 86400, 341 * 86400),
              (0, 41 * 86400, 99 * 86400), (0, 500 * 86400, 500 * 86400);
            UPDATE flow_run SET \(damage) WHERE id = 3;
            """)
            let time = try FlowRetention.reference(after: 99 * Self.day, at: 500 * Self.day, isBegunAgain: false) {
                try FlowRunTimes.stored(connection)
            }
            #expect(time / Self.day == 101)
        }
    }

    /// Each damaged row discards earlier runs of both providers. Only the last readable stretch remains.
    @Test func `only readable runs vouch for the time`() throws {
        let database = try DatabaseQueue()
        try database.write { connection in
            try connection.execute(sql: """
            CREATE TABLE flow_run (id INTEGER PRIMARY KEY, source, started, read_through);
            INSERT INTO flow_run (source, started, read_through) VALUES
              (0, 0, 86400), (0, 'bad', 30 * 86400), (0, 1, NULL), (1, 1, 1e999),
              (0, 20, 10), (0, 0, 5 * 86400), (1, 0, 6 * 86400),
              (99, 0, 32 * 86400), (0, 31 * 86400, 32 * 86400)
            """)
            let runs = try FlowRunTimes.stored(connection)
            #expect(runs.map(\.started) == [31 * Self.day])
            let time = FlowRetention.reference(after: 0, at: 32 * Self.day, isBegunAgain: false) { runs }
            #expect(time == 2 * Self.day)
        }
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
            case .run: "SELECT count(*) FROM flow_run WHERE ended = \(FlowRows.start + 200)"
            case .sessionDetails: "SELECT count(*) FROM session WHERE project_path IS NOT NULL"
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

    /// Until Sight's own runs vouch for the time, a day's work goes two days on. Then nothing that is stored holds it.
    @Test(arguments: Oldest.allCases)
    func `everything too old goes once Sight's runs vouch for the time`(oldest: Oldest) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await oldest.plant(in: fixture)
        #expect(try await fixture.number(oldest.count) > 0)
        try await fixture.measureAges(from: Self.day)
        try await fixture.live([LivedRun(days: 2000 ... 2027)], storing: false)
        #expect(try await fixture.reference() == (1 + 28 * 2) * Self.day)
        // Runs and sessions are looked at once a week.
        try await fixture.live([LivedRun(days: 2028 ... 2036)], storing: false)
        #expect(try await fixture.reference() == (2036 + LivedRun.work) * Self.day)
        #expect(try await fixture.number(oldest.count) == 0)
    }

    /// Nor does a clock that is set back move it.
    @Test func `it never goes back`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.live(LivedRun.each(0 ... 40))
        let reached = try await fixture.reference()
        for ahead in [-1, -8, -9, -40, -4000] {
            try await fixture.live(LivedRun.each(41 ... 42, ahead: ahead))
            #expect(try await fixture.reference() >= reached, "\(ahead)")
        }
    }
}

private extension FlowStoreFixture {
    /// Of connections, minutes, hours and contacts, leaves one table's rows.
    func leaveOnly(_ table: String) async throws {
        try await flows.pool.write { connection in
            for other in ["flow", "flow_minute", "flow_hour", "contact"] where other != table {
                try connection.execute(sql: "DELETE FROM \(other)")
            }
        }
    }
}
