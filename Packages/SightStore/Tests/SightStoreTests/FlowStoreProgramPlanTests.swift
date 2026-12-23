// SPDX-License-Identifier: Apache-2.0

import GRDB
@testable import SightStore
import Testing

/// How SQLite finds what a browser's programs left under another actor (store.md §15.8). The search runs every day, and
/// the clearing holds the writer.
struct FlowStoreProgramPlanTests {
    /// The tables a statement walks whole. The store has SQLite measure none of its tables, so the plan follows from
    /// the schema.
    private static func walked(by sql: String) async throws -> Set<String> {
        let fixture = try await FlowsDatabase.make()
        let details = try await fixture.pool.read { connection in
            let explained = try connection.makeStatement(sql: "EXPLAIN QUERY PLAN " + sql)
            explained.setUncheckedArguments([])
            return try Row.fetchAll(explained).map { $0["detail"] as String }
        }
        try #require(!details.isEmpty)
        return Set(details.filter { $0.hasPrefix("SCAN") }.compactMap {
            $0.split(separator: " ").dropFirst().first.map(String.init)
        }).intersection(FlowRows.tables)
    }

    /// No index holds a program, so the search goes through the processes. It does so in a snapshot, while the writer
    /// is free, and reads a connection only for a process at a browser's path.
    @Test func `the search walks the processes and no connection`() async throws {
        for sql in [StoreSQL.programs, StoreSQL.programProcesses] {
            #expect(try await Self.walked(by: sql) == ["process"], "\(sql)")
        }
    }

    /// The minutes and the hours have no index by actor, as in the scrub of a listed app.
    @Test func `the clearing walks an actor's minutes and hours, and nothing larger`() async throws {
        let statements: [(sql: String, walks: Set<String>)] = [
            (StoreSQL.programContacts, []), (StoreSQL.programPlaces, []), (StoreSQL.programFirstSeen, []),
            (StoreSQL.programUnrolled, ["flow_progress"]), (StoreSQL.programFlows, []),
            (StoreSQL.contactsAstray, []), (StoreSQL.contactDelete, []), (StoreSQL.contactSet, []),
            (StoreSQL.actorMinutesShort, ["flow_minute"]), (StoreSQL.actorHoursShort, ["flow_hour"]),
            (StoreSQL.actorMinutePlaces, []), (StoreSQL.actorMinuteTotals, []), (StoreSQL.actorHourTotals, []),
        ]
        for statement in statements {
            #expect(try await Self.walked(by: statement.sql) == statement.walks, "\(statement.sql)")
        }
    }
}
