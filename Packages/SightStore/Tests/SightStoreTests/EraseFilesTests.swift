// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightStore
import SightVitals
import Synchronization
import Testing

/// What an erase of the vitals leaves in the database's files: nothing once it says that it is done, and where it was
/// cut off, nothing once the database is open again (store.md §6).
@Suite(.timeLimit(.minutes(10)))
struct EraseFilesTests {
    /// A name and a reading that stand nowhere else in a database, so its bytes can be searched for them.
    private static let name = "only-among-these-vitals"
    private static let reading = 8123.456789012345

    /// Two hours of twenty metrics.
    private static func stored() async throws -> (fixture: StoreFixture, provider: GeneratedProvider) {
        let fixture = try await StoreFixture()
        let metrics = (0 ..< 20).map { number in
            MetricID("generated.share", instance: .named(ObservedString("\(name)-\(number)")))
        }
        let provider = GeneratedProvider(clock: fixture.clock, metrics: metrics) { _, _ in .known(reading) }
        try await fixture.simulate(provider, for: 7200)
        #expect(try await fixture.count("metric_series") == 20)
        #expect(try copies(at: fixture.databaseURL) > 20)
        return (fixture, provider)
    }

    private static func copies(at url: URL) throws -> Int {
        let stored = withUnsafeBytes(of: reading.bitPattern.bigEndian) { Data($0) }
        return try DatabaseFiles.copies(of: [Data(name.utf8), stored], at: url)
    }

    private static func owed(_ database: SightDatabase) async throws -> CompactionReason? {
        try await database.pool.read(SightDatabase.owedCompaction)
    }

    /// Where an erase has deleted the rows, and the files are not done with.
    enum Moment: CaseIterable {
        case beforeTheRebuild, beforeTheLogIsEmptied

        var statement: String {
            switch self {
            case .beforeTheRebuild: StoreSQL.vacuum
            case .beforeTheLogIsEmptied: StoreSQL.checkpointTruncate
            }
        }
    }

    // MARK: - Cancelled

    @Test func `cancelled before the rows are deleted it erases nothing and says so`() async throws {
        let (fixture, _) = try await Self.stored()
        let erasing = Task { [store = fixture.store] in
            while !Task.isCancelled {
                await Task.yield()
            }
            return try await store.eraseAll()
        }
        erasing.cancel()
        await #expect(throws: StoreError.writeFailed) { try await erasing.value }
        #expect(try await fixture.count("metric_series") == 20)
        #expect(try await Self.owed(fixture.store.database) == nil)
    }

    /// The rows are gone and only this takes them out of the files, so whoever asked may go.
    @Test(arguments: Moment.allCases)
    func `cancelled any later it runs to its end`(moment: Moment) async throws {
        let (fixture, provider) = try await Self.stored()
        let store = fixture.store
        let caller = Mutex<Task<EraseResult, any Error>?>(nil)
        let isKnown = AsyncStream<Void>.makeStream()
        try await store.database.pool.whenWriterBegins(moment.statement) { caller.withLock { $0?.cancel() } }
        let erasing = Task {
            for await _ in isKnown.stream {}
            return try await store.eraseAll()
        }
        caller.withLock { $0 = erasing }
        isKnown.continuation.finish()
        let result = try? await erasing.value
        #expect(erasing.isCancelled)
        #expect(result == .erased)
        #expect(try await fixture.count("metric_series") == 0)
        #expect(try Self.copies(at: fixture.databaseURL) == 0)
        #expect(try await Self.owed(store.database) == nil)

        try await fixture.simulate(provider, for: 600)
        #expect(try await fixture.count("metric_1m_recent") == 20 * 10, "it records again, and only from then on")
    }

    // MARK: - Cut off

    /// A crash, a kill, or a quit that does not wait.
    @Test(arguments: Moment.allCases)
    func `cut off once the rows are deleted the next start finishes it before anything reads`(
        moment: Moment
    ) async throws {
        let (fixture, _) = try await Self.stored()
        let (url, folder) = (fixture.databaseURL, fixture.folder)
        let cutOff = Mutex<Result<URL, any Error>?>(nil)
        try await fixture.store.database.pool.whenWriterBegins(moment.statement) {
            let copy = Result {
                try CrashTests.copy(url, walLength: CrashTests.walSize(url), to: folder, name: "Cut off.sqlite")
            }
            cutOff.withLock { $0 = copy }
        }
        try await fixture.store.eraseAll()
        let copy = try #require(try cutOff.withLock(\.self)?.get())
        #expect(try Self.copies(at: copy) > 0)

        let steps = Mutex<[String]>([])
        let hasAsked = DispatchSemaphore(value: 0)
        let opening = Task {
            try await SightDatabase.open(at: copy, rebuild: { connection in
                // Whoever wants to read has asked by now, and waits for the start.
                _ = hasAsked.wait(timeout: .now() + 60)
                steps.withLock { $0.append("rebuild") }
                try SightDatabase.rebuild(connection)
                steps.withLock { $0.append("rebuilt") }
            })
        }
        let reading = Task {
            hasAsked.signal()
            let database = try await opening.value
            let left = try Self.copies(at: copy)
            steps.withLock { $0.append("read") }
            let rows = try await Self.rows(in: database)
            return (left, rows)
        }
        let (left, rows) = try await reading.value
        let taken = steps.withLock(\.self)
        #expect(taken == ["rebuild", "rebuilt", "read"])
        #expect(left == 0)
        #expect(rows == [0, 0, 0])
        let database = try await opening.value
        #expect(database.compactionAtStart == .done)
        database.close()
    }

    /// What the three stores that share the database give.
    private static func rows(in database: SightDatabase) async throws -> [Int] {
        let clock = ManualStoreClock(wall: StoreFixture.at(7200))
        let answers = try #require(ProgramAnswerStore(database: database, build: "1", clock: clock))
        let vitals = MetricsStore(database: database, clock: clock)
        let flows = FlowStore(database: database)
        try await flows.scrubFarEnds(of: [])
        return try await [
            vitals.metrics(named: "generated.share").count,
            flows.changes(after: 0, limit: 10).records.count,
            answers.answers().count,
        ]
    }

    /// Someone else's connection, as a backup's, can hold the log.
    @Test func `what is kept in the files stays owed, and the next start takes it out`() async throws {
        let (fixture, _) = try await Self.stored()
        let other = try DatabasePool(path: fixture.databaseURL.path(percentEncoded: false))
        var snapshot: DatabaseSnapshot? = try other.makeSnapshot()
        _ = try await snapshot?.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM metric_series") }
        #expect(try await fixture.store.eraseAll() == .oldPagesMayRemain)
        #expect(try await fixture.count("metric_series") == 0)
        #expect(try await Self.owed(fixture.store.database) == .cleared)
        #expect(try Self.copies(at: fixture.databaseURL) > 0)

        snapshot = nil
        try other.close()
        await fixture.store.close()
        let database = try await SightDatabase.open(at: fixture.databaseURL)
        defer { database.close() }
        #expect(database.compactionAtStart == .done)
        #expect(try Self.copies(at: fixture.databaseURL) == 0)
    }

    /// What was cleared once the file was rebuilt may have left copies of its own, and has its own compaction.
    @Test func `something cleared before the log is emptied stays owed, and these vitals are out`() async throws {
        let (fixture, _) = try await Self.stored()
        let database = fixture.store.database
        try await database.pool.whenWriterBegins(StoreSQL.checkpointTruncate) {
            database.debt.withLock { $0.owe(.cleared) }
        }
        #expect(try await fixture.store.eraseAll() == .erased)
        #expect(try Self.copies(at: fixture.databaseURL) == 0)
        #expect(try await Self.owed(database) == .cleared)
        #expect(await database.compact(by: SightDatabase.rebuild) == .done)
        #expect(try await Self.owed(database) == nil)
    }

    // MARK: - Reads meanwhile

    /// The old rows stay in the files for as long as someone reads them, and the erase does not say that it is done.
    @Test func `with a read under way it is done only once that is over`() async throws {
        let (fixture, _) = try await Self.stored()
        let (store, database) = (fixture.store, fixture.store.database)
        let (isReading, mayEnd) = (AsyncStream<Void>.makeStream(), DispatchSemaphore(value: 0))
        let isOver = Mutex(false)
        let reading = Task {
            try await database.pool.read { connection in
                let count = "SELECT count(*) FROM metric_series"
                let before = try Int.fetchOne(connection, sql: count)
                isReading.continuation.finish()
                mayEnd.wait()
                isOver.withLock { $0 = true }
                return try [before, Int.fetchOne(connection, sql: count)]
            }
        }
        defer { mayEnd.signal() }
        for await _ in isReading.stream {}
        let hasBegun = Mutex(false)
        try await database.pool.whenWriterBegins(StoreSQL.vacuum) { hasBegun.withLock { $0 = true } }
        let erasing = Task {
            let result = try await store.eraseAll()
            return (result, isOver.withLock(\.self))
        }
        let deadline = ContinuousClock.now + .seconds(60)
        while !hasBegun.withLock(\.self), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(1))
        }
        let isRebuilding = hasBegun.withLock(\.self)
        #expect(isRebuilding, "the file is rebuilt while the read goes on")
        #expect(try Self.copies(at: fixture.databaseURL) > 0)
        mayEnd.signal()
        let (result, wasOver) = try await erasing.value
        #expect(result == .erased && wasOver)
        #expect(try await reading.value == [20, 20], "it read the state it began with")
        #expect(try Self.copies(at: fixture.databaseURL) == 0)
    }
}
