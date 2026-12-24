// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Synchronization
import Testing

/// What needs the database's file to itself waits for the reads under way, and never for the shared pool to be free
/// (store.md §6).
@Suite(.timeLimit(.minutes(10)))
struct DatabasePoolAloneTests {
    /// Everything in the store that asks for the file to itself, now or before.
    enum Place: CaseIterable {
        case emptyingTheLog, compacting, opening, cleaningUpAfterAnswers, erasingVitals

        func run(on fixture: FlowStoreFixture) async throws {
            let database = fixture.flows.database
            switch self {
            case .emptyingTheLog:
                await database.emptyLog()
            case .compacting:
                try await database.pool.write { try SightDatabase.oweCompaction($0, for: .cleared) }
                database.debt.withLock { $0.owe(.cleared) }
                #expect(await database.compact(by: SightDatabase.rebuild) == .done)
            case .opening:
                let another = try await SightDatabase.open(at: fixture.flows.folder.file("Another.sqlite"))
                another.close()
            case .cleaningUpAfterAnswers:
                let outcome = await ProgramAnswerStore.payDebt(of: database.pool, by: SightDatabase.truncateWAL)
                #expect(outcome == .notOwed)
            case .erasingVitals:
                let vitals = MetricsStore(database: database, clock: ManualStoreClock(wall: Made.time(0)))
                #expect(try await vitals.eraseAll() == .erased)
            }
        }
    }

    // MARK: - A pool that is full

    @Test(arguments: Place.allCases)
    func `it is done while the shared pool is full`(place: Place) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await BusyPool.during { try await place.run(on: fixture) }
    }

    /// What a person would see: a page's read stands behind whatever waits for the file to itself.
    @Test func `a read is answered while the pool is full and the log is to be emptied`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.open([MadeFlow.seen(1, at: 5)])
        let emptying = Mutex<Task<Void, Never>?>(nil)
        let stored = try await BusyPool.during {
            let database = fixture.flows.database
            emptying.withLock { $0 = Task { await database.emptyLog() } }
            // Each time this gives way the others have a turn, and the one above has asked by the end.
            for _ in 0 ..< 100 {
                await Task.yield()
            }
            return try await fixture.store.changes(after: 0, limit: 10).records.count
        }
        #expect(stored == 1)
        await emptying.withLock(\.self)?.value
    }

    /// GRDB's own barrier is the one that waits for the pool.
    @Test func `nothing else in the store asks GRDB for it`() throws {
        let sources = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../Sources/SightStore").standardizedFileURL
        let files = try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil)
        let asking = try files.filter { file in
            try String(contentsOf: file, encoding: .utf8).lowercased().contains("barrierwrite")
        }
        #expect(asking.map(\.lastPathComponent) == ["DatabasePool+Alone.swift"])
    }

    // MARK: - A cancelled task

    @Test func `in a cancelled task it is refused`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let hasRun = Mutex(false)
        let task = Task { [pool = fixture.flows.pool] in
            while !Task.isCancelled {
                await Task.yield()
            }
            try await pool.alone { _ in hasRun.withLock { $0 = true } }
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        let ran = hasRun.withLock(\.self)
        #expect(!ran)
    }

    @Test func `once it was called for a cancel does not stop it`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let (begun, isCancelled) = (AsyncStream<Void>.makeStream(), DispatchSemaphore(value: 0))
        let task = Task { [pool = fixture.flows.pool] in
            try await pool.alone { connection in
                begun.continuation.finish()
                isCancelled.wait()
                return try SightDatabase.truncateWAL(connection)
            }
        }
        for await _ in begun.stream {}
        task.cancel()
        isCancelled.signal()
        #expect(try await task.value)
    }

    /// The file may be large, and whoever opens it may go.
    @Test func `an opening that is cancelled stops its rebuild, which stays owed`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let database = fixture.flows.database
        try await database.pool.write { try SightDatabase.oweCompaction($0, for: .cleared) }
        let copy = try CrashTests.copy(
            database.url, walLength: CrashTests.walSize(database.url), to: fixture.flows.folder, name: "Owed.sqlite"
        )
        let begun = AsyncStream<Void>.makeStream()
        let opening = Task {
            try await SightDatabase.open(at: copy, rebuild: { connection in
                begun.continuation.finish()
                let deadline = ContinuousClock.now + .seconds(120)
                // Every statement of a cancelled task fails.
                while ContinuousClock.now < deadline {
                    try connection.execute(sql: "SELECT 1")
                    Thread.sleep(forTimeInterval: 0.001)
                }
            })
        }
        for await _ in begun.stream {}
        opening.cancel()
        let opened = try await opening.value
        defer { opened.close() }
        #expect(opened.compactionAtStart == .failed(.other))
        #expect(try await opened.pool.read(SightDatabase.owedCompaction) == .cleared)
    }
}
