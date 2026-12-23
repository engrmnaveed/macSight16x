// SPDX-License-Identifier: Apache-2.0

import GRDB
@testable import SightStore
import Testing

/// How SQLite finds what the retention deletes: none of it may read a large table whole for each row, and what runs
/// every day none at all (store.md §15.11).
struct FlowRetentionPlanTests {
    /// One line of a plan, with the lines it is part of.
    private struct Line {
        let detail: String
        let around: [String]
    }

    /// The plan of a statement. The store has SQLite measure none of its tables, so the plan follows from the schema.
    private static func plan(of sql: String, _ connection: Database) throws -> [Line] {
        let explained = try connection.makeStatement(sql: "EXPLAIN QUERY PLAN " + sql)
        explained.setUncheckedArguments([])
        var above: [Int: [String]] = [0: []]
        return try Row.fetchAll(explained).map { row in
            let (id, parent, detail) = (row["id"] as Int, row["parent"] as Int, row["detail"] as String)
            let around = above[parent] ?? []
            above[id] = around + [detail]
            return Line(detail: detail, around: around)
        }
    }

    /// What runs every day, with the tables it goes through. The oldest connection, minute or hour is the first entry
    /// of its index: that walk ends at its first step, or at the first connection that is not open. SQLite calls it a
    /// search where it goes through a table for a minimum, as the first of these does through the contacts. It runs
    /// only on a day that is far behind.
    private static let daily: [(sql: String, walks: Set<String>)] = [
        (StoreSQL.retentionFree, ["flow", "flow_minute", "flow_hour"]),
        (StoreSQL.expiredFlows, []), (StoreSQL.expiredMinutes, ["flow_minute"]), (StoreSQL.expiredMinutesLeft, []),
        (StoreSQL.expiredHours, ["flow_hour"]), (StoreSQL.expiredHoursLeft, []),
        (StoreSQL.expiredCoverage, ["flow_run"]), (StoreSQL.expiredGaps, ["flow_gap"]),
        (StoreSQL.expiredSessionDetails, ["session"]), (StoreSQL.expiredAny, ["flow_run"]),
        (StoreSQL.expiredContactsFind, []), (StoreSQL.expiredContactDelete, []),
        (StoreSQL.unnamedProcessesFind, []), (StoreSQL.unnamedProcessDelete, []),
        (StoreSQL.unnamedDestinationsFind, []), (StoreSQL.destinationDeleteUnnamed, []),
    ]

    /// Runs, gaps and sessions are few. Contacts, processes and destinations are gone through in the order of their
    /// keys, in a snapshot, and that is a search from the last key on.
    @Test func `what runs every day walks none of the large tables`() async throws {
        let fixture = try await FlowsDatabase.make()
        for statement in Self.daily {
            let lines = try await fixture.pool.read { try Self.plan(of: statement.sql, $0) }
            #expect(!lines.isEmpty)
            let walked = Set(lines.filter { $0.detail.hasPrefix("SCAN") }.compactMap {
                $0.detail.split(separator: " ").dropFirst().first.map(String.init)
            }).subtracting(["CONSTANT"])
            #expect(walked == statement.walks, "\(statement.sql)\n\(lines.map(\.detail))")
        }
    }

    /// Four of the tables have no index for what they name, and the weekly part reads each of them. It does so once for
    /// all its rows, never once for each.
    @Test func `what runs once a week walks a table once and not for each row`() async throws {
        let fixture = try await FlowsDatabase.make()
        for sql in [StoreSQL.unnamedSessions, StoreSQL.unnamedActors, StoreSQL.unnamedRuns, StoreSQL.unnamedAnyOld] {
            let lines = try await fixture.pool.read { try Self.plan(of: sql, $0) }
            #expect(!lines.isEmpty)
            let forEach = lines.filter { line in
                line.detail.hasPrefix("SCAN") && line.around.contains { $0.hasPrefix("CORRELATED") }
            }
            #expect(forEach.map(\.detail).isEmpty, "\(sql)\n\(lines.map(\.detail))")
        }
    }
}
