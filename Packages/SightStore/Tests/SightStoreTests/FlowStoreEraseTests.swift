// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import Synchronization
import Testing

/// Erasing the connection history: what goes, what stays, and what the caller is told (store.md §15.11).
struct FlowStoreEraseTests {
    /// Every table but the migrator's, as the schema says, so that one added later is asked about.
    private static let tables = """
    SELECT name FROM sqlite_schema WHERE type = 'table' AND name NOT LIKE 'grdb%' AND name NOT LIKE 'sqlite%'
    ORDER BY name
    """

    /// The tables another erase empties: the vitals' (`MetricsStore.eraseAll()`), and those of the person's answers
    /// (`ProgramAnswerStore.eraseAll()`). And the two that none does (`EraseCoverageTests`).
    private static let erasedElsewhere: Set = [
        "metric_series", "metric_1m_recent", "metric_1m", "metric_15m", "metric_1h", "metric_gap", "metric_progress",
        "program_answer", "program_answer_debt", "persons_browser", "own_browsers_used",
    ]

    private static let progress = """
    SELECT id, next_rev, rolled_through_rev, retained_on, retention_reference, contacts_since, erased_at
    FROM flow_progress
    """

    /// A store with a row in each of its tables, and one of the vitals'.
    private static func filled(rebuild: @escaping SightDatabase.Rebuild = SightDatabase.rebuild) async throws
        -> FlowStoreFixture
    {
        let fixture = try await FlowStoreFixture.make(clock: HandClock(), rebuild: rebuild)
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: "DELETE FROM flow_run")
            try FlowRows.insertGraph(in: connection)
            try connection.execute(sql: """
            UPDATE flow_progress SET next_rev = 7, rolled_through_rev = 3, retained_on = 86400,
              retention_reference = 90000, contacts_since = 5;
            INSERT INTO metric_series (id, source, name, instance_kind) VALUES (1, 'example', 'example.share', 0)
            """)
        }
        return fixture
    }

    // MARK: - What goes

    @Test(arguments: [true, false])
    func `swapping a link after opening cannot redirect an erase to another record`(all: Bool) async throws {
        let folder = try TemporaryFolder()
        defer { withExtendedLifetime(folder) {} }
        let original = folder.file("original.sqlite")
        let link = folder.file("record.sqlite")
        let other = try await SightDatabase.open(at: folder.file("other.sqlite"))
        defer { other.close() }
        try Data().write(to: original)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: original)
        let opened = try await SightDatabase.open(at: link)
        defer { opened.close() }
        for database in [opened, other] {
            try await database.pool.write { try FlowRows.insertGraph(in: $0) }
        }

        try FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: other.url)
        let store = FlowStore(database: opened)
        if all {
            let metrics = MetricsStore(database: opened)
            try await store.eraseEverything(with: metrics)
            await store.finishErasing(with: metrics)
        } else {
            try await store.eraseActivity(at: Made.time(500))
        }
        let count = "SELECT count(*) FROM flow"
        #expect(try await other.pool.read { try Int.fetchOne($0, sql: count) } == 1)
        #expect(try await opened.pool.read { try Int.fetchOne($0, sql: count) } == 0)
    }

    @Test func `it empties every table of the history, and none of the vitals`() async throws {
        let fixture = try await Self.filled()
        let tables = try await Set(fixture.rows(Self.tables).compactMap(\.first)).subtracting(Self.erasedElsewhere)
        #expect(tables == Set(FlowRows.tables), """
        a new table must be erased: add it to `StoreSQL.eraseFlows` and `FlowRows`, or, if another erase empties it, \
        to `erasedElsewhere`
        """)
        for table in tables {
            #expect(try await fixture.number("SELECT count(*) FROM \(table)") > 0, "\(table)")
        }
        #expect(try await fixture.store.eraseActivity(at: Made.time(500)) == .done)
        for table in tables where !["destination", "flow_progress"].contains(table) {
            #expect(try await fixture.number("SELECT count(*) FROM \(table)") == 0, "\(table)")
        }
        #expect(try await fixture.rows("SELECT id, hex(key) FROM destination") == [["1", "04"]])
        #expect(try await fixture.rows(Self.progress) == [["1", "7", "6", "NULL", "NULL", "NULL", "500.0"]])
        #expect(try await fixture.number("SELECT count(*) FROM metric_series") == 1)
        #expect(await fixture.store.compaction == .notOwed)
        #expect(try await fixture.rows("PRAGMA integrity_check") == [["ok"]])
    }

    /// Without it, a day's list would say of the hours before the erase that Sight was not running, which is not so.
    @Test func `the time of the last erase is the one fact it leaves`() async throws {
        let fixture = try await FlowStoreFixture.make(clock: HandClock())
        try await fixture.write(MadeFlow(1).opened(fixture.looks))
        try await fixture.observe(minutes: 0 ..< 5)
        #expect(try await fixture.store.lastErased() == nil)
        try await fixture.store.eraseActivity(at: Made.time(500))
        #expect(try await fixture.store.lastErased() == Made.time(500))
        let day = Made.time(0) ..< Made.time(FlowStoreFixture.day)
        let observed = try await fixture.store.observation(over: day)
        #expect(observed.runs.isEmpty && observed.gaps.isEmpty && observed.coverage.isEmpty)
        #expect(try await fixture.store.changes(after: 0, limit: 10).records.isEmpty)

        try await fixture.store.eraseActivity(at: Made.time(900))
        #expect(try await fixture.store.lastErased() == Made.time(900))
        // The day's work neither moves nor clears it, and it is there after a start.
        try await fixture.runDay(at: 400 * FlowStoreFixture.day)
        let next = FlowStore(database: fixture.flows.database)
        #expect(try await next.lastErased() == Made.time(900))
    }

    /// The pages are not written over one by one, which would take as much room in the log as the history has. The
    /// rebuilt files hold none of them.
    @Test func `it leaves no byte in the files, and does not write the history once more to clear it`() async throws {
        let sizes = Mutex<(file: Int, log: Int)>((0, 0))
        let url = Mutex<URL?>(nil)
        let fixture = try await FlowStoreFixture.make(clock: HandClock()) { connection in
            if let url = url.withLock(\.self) {
                let path = url.path(percentEncoded: false)
                let bytes = try [path, path + "-wal"].map { try Data(contentsOf: URL(filePath: $0)).count }
                sizes.withLock { $0 = (bytes[0], bytes[1]) }
            }
            try SightDatabase.rebuild(connection)
        }
        for batch in try LongDay(fixture).batches(6000) {
            try await fixture.store.write(batch)
        }
        await fixture.flows.database.emptyLog()
        #expect(try LongDay.copies(in: fixture).file.addresses > 0)
        url.withLock { $0 = fixture.flows.database.url }
        #expect(try await fixture.store.eraseActivity(at: Made.time(7000)) == .done)
        let after = try LongDay.copies(in: fixture)
        #expect(after.file == .none && after.log == .none)
        let (file, log) = sizes.withLock(\.self)
        #expect(file > 2_000_000)
        #expect(log > 0 && log < file / 4, "\(log) of \(file) bytes")
    }

    // MARK: - What comes after

    @Test(arguments: [false, true])
    func `what comes after it is stored under a new run, and its first contacts are not known`(all: Bool) async throws {
        let fixture = try await FlowStoreFixture.make(clock: HandClock())
        try await fixture.ageContactHistory()
        let flow = try MadeFlow(1)
        try await fixture.write(flow.opened(fixture.looks))
        #expect(try await fixture.record(flow).firstContact.forMac == .known(true))
        let before = try await fixture.store.changes(after: 0, limit: 10)
        try await fixture.runDay(at: 900)
        if all {
            let metrics = MetricsStore(database: fixture.flows.database, clock: ManualStoreClock(wall: Made.time(1000)))
            try await fixture.store.eraseEverything(with: metrics)
            await fixture.store.finishErasing(with: metrics)
        } else {
            try await fixture.store.eraseActivity(at: Made.time(1000))
        }
        #expect(try await fixture.refusal(of: MadeFlow(2).opened(fixture.looks)) != nil, "its run is gone")

        let run = try await fixture.store.openRun(FlowStoreFixture.looksRun)
        let next = try MadeFlow.seen(3, at: 1100)
        try await fixture.write(next.opened(run))
        let after = try await fixture.store.changes(after: before.revision, limit: 10)
        #expect(after.records.map(\.facts.connection) == [next.id], "a reader goes on from where it was")
        #expect(after.records.first?.firstContact.forMac == .unknown(.notReported))
        try await fixture.runDay(at: 2000)
        #expect(try await fixture.rows("SELECT sum(connections) FROM flow_minute") == [["1"]])
        #expect(try await fixture.number("SELECT retention_reference FROM flow_progress") == FlowRows.minute + 2000)
    }

    /// A call of the roll-ups remembers which minutes it made, by the revision the next change took. Were revisions
    /// given again from the first one on, it would take a new change for one it had counted.
    @Test func `an erase between two steps of the roll-ups hides nothing that comes after it`() async throws {
        let fixture = try await FlowStoreFixture.make(clock: HandClock())
        try await fixture.open((0 ..< 5).map { try MadeFlow.seen(UInt8($0 + 1), at: Double($0) * 3600) })
        let first = try await fixture.step()
        try #require(!first.isAll)
        let revision = try await fixture.number("SELECT next_rev FROM flow_progress")
        try await fixture.store.eraseActivity(at: Made.time(18000))
        #expect(try await fixture.number("SELECT next_rev FROM flow_progress") == revision)
        let run = try await fixture.store.openRun(FlowStoreFixture.looksRun)
        try await fixture.write(MadeFlow.seen(9, at: 1).opened(run))
        #expect(try await fixture.step(after: first).isAll)
        #expect(try await fixture.rows("SELECT minute, connections FROM flow_minute") == [["\(Made.minute)", "1"]])
    }

    /// The day's deletions are under way: what is left of them is forgotten with the rest.
    @Test func `an erase in the middle of a day's work ends it`() async throws {
        let fixture = try await FlowStoreFixture.make(clock: HandClock())
        let count = FlowRetention.connectionsAtOnce * 12
        for start in stride(from: 0, to: count, by: 5000) {
            try await fixture.open((start ..< start + 5000).map { number in
                var flow = try MadeFlow.seen(1, at: 5).ended(at: 6)
                flow.identifier = Made.id(number)
                return flow
            })
        }
        let time = 40 * FlowStoreFixture.day
        // Fifteen steps of the roll-ups come first, ten in a call.
        try await fixture.store.runJobs(at: Made.time(time))
        try await fixture.store.runJobs(at: Made.time(time + 60))
        #expect(await fixture.store.jobs.retention != nil)
        let left = try await fixture.number("SELECT count(*) FROM flow")
        #expect(left > 0 && left < count)
        try await fixture.store.eraseActivity(at: Made.time(time + 70))
        #expect(await fixture.store.jobs.retention == nil)
        try await fixture.runDay(at: time + 120)
        #expect(try await fixture.rows("SELECT count(*), rolled_through_rev = next_rev - 1 FROM flow_progress") == [
            ["1", "1"],
        ])
    }

    // MARK: - What the caller is told

    @Test func `files that could not be rebuilt are said, and stay owed`() async throws {
        let rebuilds = Rebuilds()
        let fixture = try await Self.filled(rebuild: rebuilds.run)
        rebuilds.fail(.SQLITE_FULL)
        #expect(try await fixture.store.eraseActivity(at: Made.time(500)) == .failed(.noRoom))
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 0)
        #expect(await fixture.store.compaction == .failed(.noRoom))
        #expect(try await fixture.flows.pool.read(SightDatabase.owedCompaction) == .cleared)
        rebuilds.fail(nil)
        #expect(await fixture.store.compactIfOwed() == .done)
    }

    @Test func `where it throws, nothing was erased`() async throws {
        let fixture = try await Self.filled()
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: """
            CREATE TRIGGER fails BEFORE DELETE ON flow_run BEGIN SELECT RAISE(ABORT, 'made up'); END
            """)
        }
        let before = try await fixture.contents()
        await #expect(throws: FlowSinkError.self) { try await fixture.store.eraseActivity(at: Made.time(500)) }
        #expect(try await fixture.contents() == before)
        #expect(await fixture.store.compaction == .notOwed)

        let isCancelled = Task { [store = fixture.store] in
            while !Task.isCancelled {
                await Task.yield()
            }
            try await store.eraseActivity(at: Made.time(500))
        }
        isCancelled.cancel()
        await #expect(throws: FlowSinkError.writeFailed) { try await isCancelled.value }
        #expect(try await fixture.contents() == before)

        fixture.flows.database.close()
        await #expect(throws: FlowSinkError.notOpen) { try await fixture.store.eraseActivity(at: Made.time(500)) }
    }
}

private extension FlowStoreFixture {
    /// One step of the roll-ups, after those a call has made.
    func step(after progress: FlowRollUps.Progress = FlowRollUps.Progress()) async throws -> FlowRollUps.Progress {
        try await flows.pool.write { connection in
            var rollUps = try FlowRollUps(connection, classifier: MadeServices.classifier)
            return try rollUps.step(after: progress)
        }
    }
}
