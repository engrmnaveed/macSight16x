// SPDX-License-Identifier: Apache-2.0

import GRDB
@testable import SightStore
import Testing

/// How SQLite finds what a browser's programs left under another actor (store.md §15.8). The search runs every day, and
/// the clearing holds the writer.
struct FlowStoreProgramPlanTests {
    /// The steps SQLite takes for a statement. The store has it measure none of its tables, so they follow from the
    /// schema.
    private static func plan(of sql: String) async throws -> [String] {
        let fixture = try await FlowsDatabase.make()
        let steps = try await fixture.pool.read { connection in
            let explained = try connection.makeStatement(sql: "EXPLAIN QUERY PLAN " + sql)
            explained.setUncheckedArguments([])
            return try Row.fetchAll(explained).map { $0["detail"] as String }
        }
        try #require(!steps.isEmpty)
        return steps
    }

    /// The tables a statement walks whole.
    private static func walked(by sql: String) async throws -> Set<String> {
        try await Set(plan(of: sql).filter { $0.hasPrefix("SCAN") }.compactMap {
            $0.split(separator: " ").dropFirst().first.map(String.init)
        }).intersection(FlowRows.tables)
    }

    /// A sort is done in memory. To tell which places there are, SQLite holds each of them once, and that is fine.
    @Test func `nothing sorts all that an actor has`() async throws {
        for sql in [
            StoreSQL.scrubExtent, StoreSQL.scrubCandidates, StoreSQL.scrubUnrolled, StoreSQL.programFound,
            StoreSQL.actorPlaces, StoreSQL.actorContacts, StoreSQL.actorMinutesShort, StoreSQL.actorHoursShort,
        ] {
            let sorts = try await Self.plan(of: sql).filter {
                $0.contains("B-TREE FOR GROUP BY") || $0.contains("B-TREE FOR ORDER BY") || $0.contains("MERGE")
            }
            #expect(sorts.isEmpty, "\(sql)")
        }
    }

    /// No index holds a program, so the search goes through the processes. It does so in a snapshot, while the writer
    /// is free, and reads a connection only for a process at a browser's path.
    @Test func `the search walks the processes and no connection`() async throws {
        for sql in [StoreSQL.programs, StoreSQL.programProcesses] {
            #expect(try await Self.walked(by: sql) == ["process"], "\(sql)")
        }
    }

    /// The scrub of a listed app goes through everyone's minutes and hours, a part of them at a time.
    @Test func `the scrub finds each part without going through the rest`() async throws {
        for sql in [
            StoreSQL.scrubBound, StoreSQL.scrubFlows, StoreSQL.scrubContacts, StoreSQL.scrubMinuteBound,
            StoreSQL.scrubMinuteTotals, StoreSQL.scrubHourBound, StoreSQL.scrubHourTotals,
        ] {
            #expect(try await Self.walked(by: sql).isEmpty, "\(sql)")
        }
    }

    /// The minutes and the hours have no index by actor.
    @Test func `the clearing walks an actor's minutes and hours, and nothing larger`() async throws {
        let statements: [(sql: String, walks: Set<String>)] = [
            (StoreSQL.programFound, ["flow_progress"]), (StoreSQL.programContactOlder, []),
            (StoreSQL.programBound, []), (StoreSQL.programFlows, []),
            (StoreSQL.actorPlaces, []), (StoreSQL.actorContacts, []),
            (StoreSQL.actorMinuteRows, []), (StoreSQL.actorHourRows, []),
            (StoreSQL.contactDelete, []), (StoreSQL.contactSet, []),
            (StoreSQL.actorMinutesShort, ["flow_minute"]), (StoreSQL.actorHoursShort, ["flow_hour"]),
            (StoreSQL.actorMinutePlaces, []), (StoreSQL.actorMinuteTotals, []), (StoreSQL.actorHourTotals, []),
        ]
        for statement in statements {
            #expect(try await Self.walked(by: statement.sql) == statement.walks, "\(statement.sql)")
        }
    }
}
