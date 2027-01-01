// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import Testing

/// A migration that adds a table must say whether it goes with the record or stays with the person's browsers.
struct EraseCoverageTests {
    /// The tables of the vitals, which `MetricsStore.eraseAll()` empties. Its progress keeps its one row, cleared.
    private static let vitals: Set = [
        "metric_series", "metric_1m_recent", "metric_1m", "metric_15m", "metric_1h", "metric_gap", "metric_progress",
    ]

    /// The connections and what they name, which `FlowStore.eraseActivity(at:)` empties. The destination not kept and
    /// the one row of their progress stay.
    private static let connections = Set(FlowRows.tables)

    /// The person's answers, which `ProgramAnswerStore.eraseAll()` empties, and the mark it takes away once no copy of
    /// one is left.
    private static let answers: Set = ["program_answer", "program_answer_debt"]

    /// The person's own browsers, and the number of the last list of Sight's own (`../decisions.md` #196 d; store.md
    /// §19). Without them Sight would store at once where those browsers connect.
    private static let stays: Set = ["persons_browser", "own_browsers_used"]

    private static func fill(_ pool: DatabasePool) async throws -> Contents {
        try await pool.write { connection in
            for identifier in StoreMigrations.identifiers {
                try MigrationTests.sampleRows[identifier]?.insert(connection)
            }
        }
        return try await pool.read(MigrationTests.contents)
    }

    @Test func `the whole record commits together, and only then is memory forgotten`() async throws {
        let fixture = try await AnswerFixture.make()
        let database = fixture.flows.database
        let rebuilds = Rebuilds()
        let store = FlowStore(
            database: database, classifier: MadeServices.classifier, clock: HandClock(), rebuild: rebuilds.run
        )
        let metrics = MetricsStore(database: database, clock: fixture.clock)
        let hold = store.holdWriting()
        _ = try await Self.fill(database.pool)
        try await database.pool.write { try $0.execute(sql: StoreSQL.answersDebtOwed) }
        let filled = try await database.pool.read(MigrationTests.contents)
        #expect(filled.values.allSatisfy { !$0.isEmpty })
        await #expect(throws: RecordDeletionError.other) {
            try await store.eraseEverything(with: metrics, beforeAnswers: { connection in
                try connection.execute(sql: """
                CREATE TEMP TRIGGER refuse BEFORE DELETE ON program_answer
                BEGIN SELECT RAISE(ABORT, 'refused'); END
                """)
            }, beforeCommit: {})
        }
        #expect(try await database.pool.read(MigrationTests.contents) == filled)
        await #expect(throws: RecordDeletionError.noRoom) {
            try await store.eraseEverything(with: metrics) { throw DatabaseError(resultCode: .SQLITE_FULL) }
        }
        #expect(try await database.pool.read(MigrationTests.contents) == filled)
        #expect(store.hold === hold && database.storeTime == nil)
        #expect(await store.compaction == .notOwed)
        try await store.eraseEverything(with: metrics)
        #expect(store.hold === hold && database.storeTime != nil)
        #expect(try await store.lastErased() == database.storeTime?.time)
        #expect(try await fixture.owes())
        #expect(try await database.pool.read(SightDatabase.owedCompaction) == .cleared)
        // A timer can have left its actor before the erase and still be waiting to register its rebuild.
        #expect(await database.compactUnlessQuitting(by: rebuilds.run) == .owed)
        #expect(rebuilds.runs == 0)
        await store.finishErasing(with: metrics)
        #expect(rebuilds.runs == 1)
        let after = try await database.pool.read(MigrationTests.contents)
        Self.checkErased(filled, after)
        let new = AnswerFixture.program(400)
        try await fixture.store.keep(.agent, for: new)
        #expect(try await fixture.store.answers() == [new: .agent])
    }

    @Test func `deleting everything clears the vitals job marks and retention reference`() async throws {
        let fixture = try await AnswerFixture.make()
        let database = fixture.flows.database
        let store = FlowStore(database: database, classifier: MadeServices.classifier, clock: HandClock())
        let metrics = MetricsStore(database: database, clock: fixture.clock)
        let prior = StoreProgress(
            pulledThrough: 194_460, movedThrough: 194_400, downsampledThrough: 86400,
            retainedOn: 172_800, retentionReference: 194_455
        )
        try await database.pool.write { try prior.save($0) }
        try #require(try await metrics.loadedProgress() == prior)

        try await store.eraseEverything(with: metrics)
        await store.finishErasing(with: metrics)
        let saved = try await database.pool.read(StoreProgress.load)
        #expect(saved.pulledThrough == Made.minute)
        #expect(saved.movedThrough == nil)
        #expect(saved.downsampledThrough == nil)
        #expect(saved.retainedOn == nil)
        #expect(saved.retentionReference == nil)
        let cached = try await metrics.loadedProgress()
        #expect(try await database.pool.read { try cached.isStored($0) })
    }

    @Test func `the files and the answers are tried again and only known lack of room is named`() async throws {
        let fixture = try await AnswerFixture.make()
        let database = fixture.flows.database
        let rebuilds = Rebuilds()
        let store = FlowStore(
            database: database, classifier: MadeServices.classifier, clock: HandClock(), rebuild: rebuilds.run
        )
        let metrics = MetricsStore(database: database, clock: fixture.clock)
        _ = try await Self.fill(database.pool)
        rebuilds.fail(.SQLITE_FULL)
        try await store.eraseEverything(with: metrics)
        #expect(await store.cleanup() == .owed)
        await store.finishErasing(with: metrics)
        #expect(await store.cleanup() == .failed(.noRoom))
        rebuilds.fail(.SQLITE_IOERR)
        await store.compactIfOwed()
        #expect(await store.cleanup() == .failed(.other))
        rebuilds.fail(nil)
        await store.compactIfOwed()
        #expect(await store.cleanup() == .notOwed)
        try await database.pool.write { try $0.execute(sql: StoreSQL.answersDebtOwed) }
        #expect(await store.cleanup() == .failed(.other))
        await store.retryCleanup()
        #expect(await store.cleanup() == .notOwed)
        #expect(rebuilds.runs == 3)
    }

    private static func checkErased(_ filled: Contents, _ after: Contents) {
        let controls: Set = ["metric_progress", "flow_progress", "destination"]
        #expect(controls.allSatisfy { after[$0]?.count == 1 })
        #expect(Set(after.filter { !$0.value.isEmpty }.keys) == Self.stays.union(controls))
        #expect(Self.stays.allSatisfy { after[$0] == filled[$0] })
    }
}

extension EraseCoverageTests {
    @Test(.serialized, arguments: DamagedMark.all, DamagedMark.values)
    func `an open record can be erased with damaged marks`(_ mark: DamagedMark, value: DatabaseValue) async throws {
        let fixture = try await mark.stored()
        let database = fixture.flows.database
        let store = fixture.store
        try await database.pool.write { connection in
            for version in ["metrics-1", "answers-1", "browsers-1"] {
                try MigrationTests.sampleRows[version]?.insert(connection)
            }
        }
        try await mark.plant(value, in: database)
        if mark.stopsClearing {
            await #expect(throws: FlowSinkError.writeFailed) { try await store.scrubFarEnds(of: MadeProgram.browsers) }
            #expect(store.clearing == .failed(.databaseFailed))
        } else {
            try await store.scrubFarEnds(of: MadeProgram.browsers)
        }
        let filled = try await database.pool.read(MigrationTests.contents)
        let traces = [Data("com.example.helper".utf8), Data("network.received".utf8), Data(mark.path.utf8)]
        for trace in traces {
            try #require(try DatabaseFiles.copies(of: [trace], at: database.url) > 0)
        }
        let metrics = MetricsStore(database: database, clock: ManualStoreClock(wall: Made.time(600)))
        try await store.eraseEverything(with: metrics)
        await store.finishErasing(with: metrics)
        let after = try await database.pool.read(MigrationTests.contents)
        Self.checkErased(filled, after)
        #expect(await store.cleanup() == .notOwed)
        #expect(try await fixture.rows("PRAGMA integrity_check") == [["ok"]])
        let marks = [Data("damaged-mark".utf8), Data("broken-mark".utf8)]
        #expect(try DatabaseFiles.copies(of: traces + marks + [FlowRows.remoteAddress], at: database.url) == 0)

        // The pipeline presents the same list again before opening its next run.
        try await store.scrubFarEnds(of: MadeProgram.browsers)
        let run = try await store.openRun(FlowStoreFixture.looksRun)
        let next = try MadeFlow.seen(2, at: 610, to: 8)
        try await fixture.write(next.opened(run))
        #expect(try await fixture.record(next).facts.remote == next.remote)
    }

    /// A later migration can make SQLite spell another definition differently. Read the exceptions from the
    /// erase's own query, which returns NULL in place of the text it leaves out.
    @Test func `only the definitions a migration rewrites are left out of the text comparison`() async throws {
        let folder = try TemporaryFolder()
        let pool = try MigrationTests.pool(folder)
        defer { try? pool.close() }
        let migrator = StoreMigrations.migrator()
        var previous: [String: Data] = [:]
        var rewritten: Set<String> = []
        for identifier in StoreMigrations.identifiers {
            try migrator.migrate(pool, upTo: identifier)
            let current = try await pool.read { connection in
                let rows = try Row.fetchAll(connection, sql: StoreSQL.sightDefinitions)
                return Dictionary(uniqueKeysWithValues: rows.map { ($0[0] as String, $0[1] as Data) })
            }
            rewritten.formUnion(previous.keys.filter { previous[$0] != current[$0] })
            previous = current
        }
        let skipped = try await pool.read { connection in
            let rows = try Row.fetchAll(connection, sql: StoreSQL.eraseSchema)
            return Set(rows.filter { $0.hasNull(atIndex: 3) }.map { ($0[0] as String) + " " + ($0[1] as String) })
        }
        #expect(rewritten == skipped.intersection(previous.keys))
    }

    @Test(arguments: [
        "CREATE TABLE other (name TEXT)",
        "ALTER TABLE flow_progress ADD COLUMN copy TEXT",
        "CREATE TRIGGER keep BEFORE DELETE ON program_answer BEGIN SELECT RAISE(IGNORE); END",
        StoreSQL.extraIndex, StoreSQL.extraView, StoreSQL.extraGeneratedColumn, StoreSQL.statistics,
        StoreSQL.otherIndexColumn, StoreSQL.reorderedIndex, StoreSQL.otherPredicate, StoreSQL.descendingKey,
        StoreSQL.otherType, StoreSQL.nullableFinish, StoreSQL.otherDefault, StoreSQL.otherKey,
        StoreSQL.missingSessionReference, StoreSQL.processWithoutStrict,
    ])
    func `an unfamiliar schema refuses the whole act`(sql: String) async throws {
        let fixture = try await AnswerFixture.make()
        let database = fixture.flows.database
        try await database.pool.write { try $0.execute(sql: sql) }
        let before = try await Self.fill(database.pool)
        await #expect(throws: RecordDeletionError.other) {
            try await FlowStore(database: database).eraseEverything(with: MetricsStore(database: database))
        }
        #expect(try await database.pool.read(MigrationTests.contents) == before)
    }

    @Test func `another spelling of all three altered tables still lets the whole record go`() async throws {
        let fixture = try await AnswerFixture.make()
        let database = fixture.flows.database
        try await database.pool.write { connection in
            let before = try String.fetchAll(connection, sql: StoreSQL.alteredDefinitions)
            try connection.execute(sql: StoreSQL.otherSpelling)
            let after = try String.fetchAll(connection, sql: StoreSQL.alteredDefinitions)
            try #require(before.count == 3 && after.count == 3)
            try #require(zip(before, after).allSatisfy { $0 != $1 })
        }
        let filled = try await Self.fill(database.pool)
        let store = FlowStore(database: database)
        let metrics = MetricsStore(database: database, clock: fixture.clock)
        await #expect(throws: Never.self) { try await store.eraseEverything(with: metrics) }
        await store.finishErasing(with: metrics)
        let after = try await database.pool.read(MigrationTests.contents)
        Self.checkErased(filled, after)
    }

    @Test(arguments: ["before", "after"])
    func `a kill on either side of commit leaves a whole record or a clean one`(when: String) async throws {
        let folder = try TemporaryFolder()
        defer { withExtendedLifetime(folder) {} }
        let file = folder.file("record.sqlite")
        let database = try await SightDatabase.open(at: file)
        let filled = try await Self.fill(database.pool)
        try #require(database.close())
        let child = Process()
        child.executableURL = try CrashTests.writer()
        child.arguments = [file.path(percentEncoded: false), "erase", when]
        let (exit, done) = AsyncStream<Void>.makeStream()
        child.terminationHandler = { _ in done.finish() }
        try child.run()
        for await _ in exit {}
        try #require(child.terminationReason == .uncaughtSignal && child.terminationStatus == SIGKILL)
        let reopened = try await SightDatabase.open(at: file)
        defer { reopened.close() }
        let after = try await reopened.pool.read(MigrationTests.contents)
        if when == "before" {
            #expect(after == filled)
        } else {
            Self.checkErased(filled, after)
            #expect(reopened.compactionAtStart == .done)
        }
    }

    @Test func `every table is emptied by one erase, but for the person's browsers`() async throws {
        let fixture = try await AnswerFixture.make()
        let pool = fixture.flows.pool
        try await pool.write { connection in
            for identifier in StoreMigrations.identifiers {
                try MigrationTests.sampleRows[identifier]?.insert(connection)
            }
            try connection.execute(sql: StoreSQL.answersDebtOwed)
        }
        let filled = try await pool.read(MigrationTests.contents)
        let known = Self.vitals.union(Self.connections).union(Self.answers).union(Self.stays)
        #expect(Set(filled.keys).subtracting(known) == [], "tables that no erase empties")
        #expect(known.subtracting(filled.keys) == [], "tables that are not there")
        #expect(filled.filter(\.value.isEmpty).keys.sorted() == [], "tables with no row to erase")

        try await fixture.store.eraseAll()
        let withoutAnswers = try await pool.read(MigrationTests.contents)
        #expect(Self.changed(filled, withoutAnswers) == Self.answers)
        try await MetricsStore(database: fixture.flows.database, clock: fixture.clock).eraseAll()
        let withoutVitals = try await pool.read(MigrationTests.contents)
        #expect(Self.changed(withoutAnswers, withoutVitals) == Self.vitals)
        try await FlowStore(database: fixture.flows.database).eraseActivity(at: Made.time(500))
        let withoutConnections = try await pool.read(MigrationTests.contents)
        #expect(Self.changed(withoutVitals, withoutConnections) == Self.connections)

        let rowStays: Set = ["metric_progress", "flow_progress", "destination"]
        let emptied = known.subtracting(rowStays).subtracting(Self.stays)
        #expect(Set(withoutConnections.filter(\.value.isEmpty).keys) == emptied)
        #expect(rowStays.allSatisfy { withoutConnections[$0]?.count == 1 })
        #expect(Self.changed(filled, withoutConnections) == known.subtracting(Self.stays))
    }

    private typealias Contents = [String: [[DatabaseValue]]]

    /// The tables whose rows differ.
    private static func changed(_ before: Contents, _ after: Contents) -> Set<String> {
        Set(before.keys.filter { before[$0] != after[$0] })
    }
}
