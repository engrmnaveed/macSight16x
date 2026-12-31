// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import Testing

/// The weekly deletion of sessions, actors and runs that nothing names, which runs with SQLite's own check of
/// references off (store.md §15.11): what it deletes, that it leaves no reference to nothing, and that the check is on
/// for everything else.
struct FlowRetentionWeeklyTests {
    private static let year = 365 * FlowStoreFixture.day

    /// A day in the week after the one whose work `make` leaves as done.
    private static let weekLater = year + 8 * FlowStoreFixture.day

    /// Ids the graph and its rows do not use, for a session, an actor and a run that are old.
    private static let old = 50

    /// The three tables whose rows go once a week, with a row of each that is old enough and named by nothing.
    private static let parents: [String: Columns] = [
        "session": FlowRows.fresh("session", FlowRows.columns([
            "id": old, "uuid": FlowRows.uuid(0x50), "root_pid": 6000, "outer": nil,
            "end_last_seen": FlowRows.start + 9, "end_found_gone": FlowRows.start + 9, "end_exact": 0,
        ])),
        "actor": FlowRows.fresh("actor", FlowRows.columns([
            "id": old, "uuid": FlowRows.uuid(0x51), "key": Data("/Applications/Gone.app".utf8), "name": "Gone",
        ])),
        "flow_run": FlowRows.fresh("flow_run", FlowRows.columns([
            "id": old, "latest_look": nil, "read_through": FlowRows.start + 9, "ended": FlowRows.start + 9,
        ])),
    ]

    private struct Reference {
        let table: String
        let column: String
        let parent: String
    }

    /// Every reference to one of the three there is, as the schema says.
    private static func references(_ connection: Database) throws -> [Reference] {
        try FlowRows.tables.flatMap { table in
            try Row.fetchAll(connection, sql: "SELECT * FROM pragma_foreign_key_list(?)", arguments: [table])
                .map { Reference(table: table, column: $0["from"], parent: $0["table"]) }
                .filter { parents[$0.parent] != nil }
        }
    }

    /// A store with the graph of right rows and the three old ones, whose ages are measured from over a year later.
    private static func make() async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: "DELETE FROM flow_run")
            try FlowRows.insertGraph(in: connection)
            for (table, columns) in parents {
                try FlowRows.write(table, columns, in: connection)
            }
        }
        try await fixture.measureAges(from: year + 10)
        return fixture
    }

    private static func isThere(_ table: String, _ connection: Database) throws -> Bool {
        try Bool.fetchOne(connection, sql: "SELECT EXISTS (SELECT 1 FROM \(table) WHERE id = \(old))") ?? false
    }

    private static func deleteWeekly(_ connection: Database) throws {
        try FlowRetention(connection, classifier: MadeServices.classifier).deleteUnnamedWeekly()
    }

    // MARK: - What goes

    @Test func `sessions, actors and runs that nothing names go, and what the graph names stays`() async throws {
        let fixture = try await Self.make()
        let kept = ["session": [["1"]], "actor": [["1"], ["2"]], "flow_run": [["1"], ["2"]]]
        try await fixture.flows.database.writeUnchecked(Self.deleteWeekly)
        // Nothing names actor 1, an app, so it goes too, at any age.
        for (table, ids) in kept where table != "actor" {
            #expect(try await fixture.rows("SELECT id FROM \(table) ORDER BY id") == ids, "\(table)")
        }
        #expect(try await fixture.rows("SELECT id FROM actor") == [["2"]])
    }

    /// Whatever the schema refers to them with is asked for, a column that a later migration adds included: this fails
    /// until the statements and the check know it.
    @Test func `each reference there is keeps the row it names`() async throws {
        let fixture = try await Self.make()
        let references = try await fixture.flows.pool.read(Self.references)
        #expect(references.count == 13, "\(references)")
        for reference in references {
            let (table, column) = (reference.table, reference.column)
            let stays = try await fixture.flows.database.writeUnchecked { connection in
                var stays = false
                try FlowRows.tryAlone(in: connection) {
                    // The graph's own row. Two of the tables have no row ids, and one row each.
                    let key = ["contact", "flow_coverage"].contains(table) ? "true"
                        : "rowid = (SELECT min(rowid) FROM \(table))"
                    try connection.execute(sql: "UPDATE \(table) SET \(column) = \(Self.old) WHERE \(key)")
                    try #require(connection.changesCount == 1, "\(table).\(column)")
                    try Self.deleteWeekly(connection)
                    stays = try Self.isThere(reference.parent, connection)
                }
                return stays
            }
            #expect(stays, "\(table).\(column)")
        }
    }

    @Test func `a session or a run that is open, or ended less than a year ago, stays`() async throws {
        let fixture = try await Self.make()
        for ages in [["NULL", "NULL"], ["\(FlowRows.start + 10)", "\(FlowRows.start + 10)"]] {
            try await fixture.flows.pool.write { connection in
                try connection.execute(sql: """
                UPDATE session SET end_found_gone = \(ages[0]), end_last_seen = \(ages[0]),
                  end_exact = CASE WHEN \(ages[0]) IS NULL THEN NULL ELSE 0 END WHERE id = \(Self.old);
                UPDATE flow_run SET ended = \(ages[1]) WHERE id = \(Self.old)
                """)
            }
            let stay = try await fixture.flows.database.writeUnchecked { connection in
                try Self.deleteWeekly(connection)
                return try [Self.isThere("session", connection), Self.isThere("flow_run", connection)]
            }
            #expect(stay == [true, true])
        }
    }

    // MARK: - A reference to nothing

    /// A row names an actor that is not there, as a fault in a statement would leave it.
    @Test func `where a row would name nothing none of it is kept, and it is tried again a week later`() async throws {
        let fixture = try await Self.make()
        try await fixture.flows.database.writeUnchecked { connection in
            try connection.execute(sql: "UPDATE session SET actor = 77 WHERE id = 1")
        }
        let first = Self.weekLater
        try await fixture.runDay(at: first)
        #expect(await fixture.store.danglingReferences == 1)
        for table in Self.parents.keys {
            #expect(try await fixture.flows.pool.read { try Self.isThere(table, $0) }, "\(table)")
        }
        try await fixture.flows.database.writeUnchecked { connection in
            try connection.execute(sql: "UPDATE session SET actor = 2 WHERE id = 1")
        }
        // Weeks begin on Thursdays, as 1970 did.
        let week = 7 * FlowStoreFixture.day
        let next = ((FlowRows.start + first) / week).rounded(.up) * week - FlowRows.start
        try await fixture.runDay(at: next - 1)
        #expect(await fixture.store.danglingReferences == 1)
        #expect(try await fixture.flows.pool.read { try Self.isThere("session", $0) })
        try await fixture.runDay(at: next)
        #expect(await fixture.store.danglingReferences == 0)
        for table in Self.parents.keys {
            #expect(try await !fixture.flows.pool.read { try Self.isThere(table, $0) }, "\(table)")
        }
    }

    // MARK: - The check is on

    /// Whether every connection of the store checks references, by its setting and by what it does.
    private static func checks(_ database: SightDatabase) async throws -> Bool {
        let setting = "PRAGMA foreign_keys"
        let reads = try await database.pool.read { try Int.fetchOne($0, sql: setting) }
        let writes = try await database.pool.writeWithoutTransaction { try Int.fetchOne($0, sql: setting) }
        let refusal = try await database.pool.write { connection in
            FlowsDatabase.refusal { try connection.execute(sql: "UPDATE session SET actor = 99") }
        }
        return reads == 1 && writes == 1 && refusal?.code == .SQLITE_CONSTRAINT_FOREIGNKEY
    }

    @Test func `the store checks references after the job, an error, an interruption and a cancelled task`(
    ) async throws {
        let fixture = try await Self.make()
        let database = fixture.flows.database
        #expect(try await Self.checks(database), "once it is opened")
        let isOff = try await database.writeUnchecked { try Int.fetchOne($0, sql: "PRAGMA foreign_keys") }
        #expect(isOff == 0)
        #expect(try await Self.checks(database), "after one that ended well")

        await #expect(throws: DatabaseError.self) {
            try await database.writeUnchecked { connection in
                try connection.execute(sql: "DELETE FROM actor")
                try connection.execute(sql: "DELETE FROM no_such_table")
            }
        }
        #expect(try await Self.checks(database), "after an error")

        await #expect(throws: DatabaseError.self) {
            try await database.writeUnchecked { connection in
                try connection.execute(sql: "DELETE FROM actor")
                connection.add(function: DatabaseFunction("interrupt", argumentCount: 0) { _ in
                    throw DatabaseError(resultCode: .SQLITE_INTERRUPT)
                })
                try connection.execute(sql: "SELECT interrupt()")
            }
        }
        #expect(try await Self.checks(database), "after an interruption")
        #expect(try await fixture.number("SELECT count(*) FROM actor") == 3, "neither left anything")

        let began = AsyncStream<Void>.makeStream()
        let release = DispatchSemaphore(value: 0)
        let task = Task {
            try await database.writeUnchecked { connection in
                began.continuation.finish()
                release.wait()
                try Self.deleteWeekly(connection)
            }
        }
        for await _ in began.stream {}
        task.cancel()
        release.signal()
        try await task.value
        #expect(try await Self.checks(database), "after a cancelled task")
        #expect(try await fixture.rows("SELECT id FROM session") == [["1"]], "it ended whole")
    }

    @Test func `the day's deletion leaves a replacement whole and retries on the original file`() async throws {
        let fixture = try await Self.make()
        let other = try await Self.make()
        let expected = try await other.flows.pool.read(MigrationTests.contents)
        try #require(try await other.flows.pool.barrierWriteWithoutTransaction(SightDatabase.truncateWAL))
        try #require(other.flows.database.close())
        let file = fixture.flows.database.url
        let folder = fixture.flows.folder.url
        let replacement = other.flows.database.url
        let held = other.flows.folder.file("held")
        // Swap after the last read so the earlier steps on the pool cannot refuse the job first.
        try await fixture.flows.pool.read { reader in
            reader.trace(options: .profile) { event in
                guard case let .profile(statement, _) = event, statement.sql == StoreSQL.unnamedAnyOld else { return }
                do {
                    try FileManager.default.moveItem(at: folder, to: held)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                    try FileManager.default.copyItem(at: replacement, to: file)
                } catch {
                    Issue.record(error)
                }
            }
        }
        await #expect(throws: FlowSinkError.writeFailed) { try await fixture.runDay(at: Self.weekLater) }
        #expect(await fixture.store.jobs.retention?.step == .unnamedWeekly)
        let copy = try DatabaseQueue(path: fixture.flows.pool.path)
        #expect(try await copy.read(MigrationTests.contents) == expected)
        try copy.close()
        try FileManager.default.moveItem(at: folder, to: other.flows.folder.file("replacement"))
        try FileManager.default.moveItem(at: held, to: folder)
        try await fixture.flows.pool.read { $0.trace() }
        try await fixture.runDay(at: Self.weekLater + FlowJobSchedule.retryInterval + 60)
        #expect(try await fixture.rows("SELECT id FROM session") == [["1"]])
    }

    @Test func `the store checks references after the weekly job, and once it is opened again`() async throws {
        let fixture = try await Self.make()
        try await fixture.runDay(at: Self.weekLater)
        #expect(try await fixture.rows("SELECT id FROM session") == [["1"]])
        #expect(try await Self.checks(fixture.flows.database))
        let url = fixture.flows.database.url
        fixture.flows.database.close()
        let again = try await SightDatabase.open(at: url)
        #expect(try await Self.checks(again))
        again.close()
    }

    /// A quit closes the store. What is then at work was begun before, and ends whole.
    @Test func `a store closed while the job is at work is whole when it is opened again`() async throws {
        let fixture = try await Self.make()
        let database = fixture.flows.database
        let began = AsyncStream<Void>.makeStream()
        let release = DispatchSemaphore(value: 0)
        let work = Task {
            try await database.writeUnchecked { connection in
                try Self.deleteWeekly(connection)
                began.continuation.finish()
                release.wait()
            }
        }
        for await _ in began.stream {}
        let quit = Task.detached { database.close() }
        release.signal()
        try await work.value
        #expect(await quit.value)
        let again = try await SightDatabase.open(at: database.url)
        #expect(try await Self.checks(again))
        let ids = try await FlowStoreFixture.rows("SELECT id FROM session", in: again)
        #expect(ids == [["1"]])
        let whole = try await again.pool.read { connection in
            try (
                String.fetchAll(connection, sql: "PRAGMA integrity_check"),
                Row.fetchAll(connection, sql: "PRAGMA foreign_key_check").count
            )
        }
        #expect(whole == (["ok"], 0))
        again.close()
    }

    @Test func `the check of references looks at every table that refers to one of the three`() async throws {
        let fixture = try await Self.make()
        let tables = try await Set(fixture.flows.pool.read(Self.references).map(\.table))
        let asked = tables.filter { StoreSQL.danglingReferences.contains("pragma_foreign_key_check('\($0)')") }
        #expect(asked == tables)
    }
}
