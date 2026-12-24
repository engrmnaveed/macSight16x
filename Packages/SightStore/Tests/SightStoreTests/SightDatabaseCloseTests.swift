// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Synchronization
import Testing

/// What closing the database says (store.md §17): "closed" only when no connection is open any more, since what follows
/// may delete the files.
@Suite(.timeLimit(.minutes(10)))
struct SightDatabaseCloseTests {
    /// A statement that nobody has let go of, which keeps SQLite from closing its connection. It is only held.
    private final class Held: @unchecked Sendable {
        /// Set and cleared by one task, one after the other.
        var statement: Statement?
    }

    enum Connection: CaseIterable {
        case writer, reader
    }

    @Test func `a database that closed says so, however often it is asked`() async throws {
        let folder = try TemporaryFolder()
        let database = try await SightDatabase.open(at: folder.file("Sight.sqlite"))
        _ = try await database.pool.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM metric_series") }
        #expect(!database.isClosed)
        #expect(database.close())
        #expect(database.close())
        #expect(database.isClosed)
        await #expect(throws: DatabaseError.self) { try await database.pool.read { _ in } }
    }

    /// The erase and the weekly deletion write on a connection of their own, which would make the file again. They look
    /// first, and the database may close between their look and this.
    @Test func `once it has closed, a write that opens a connection of its own makes no file`() async throws {
        let folder = try TemporaryFolder()
        let database = try await SightDatabase.open(at: folder.file("Data/Sight.sqlite"))
        #expect(database.close())
        try Data().write(to: folder.file("Data/notes.txt"))
        #expect(await StoreFiles(of: database.url).delete() == .deletedButNotFolder)
        await #expect(throws: StoreError.closed) { try await database.writeUnchecked { _ in } }
        #expect(try LeftRecord.contents(of: folder.file("Data")) == ["notes.txt": Data()])
    }

    @Test func `the vitals' store says what its database says`() async throws {
        let fixture = try await StoreFixture()
        #expect(await fixture.store.close())
        #expect(fixture.store.database.isClosed)
    }

    /// GRDB's own second call finds nothing to close and throws no error, though the first left a reader open.
    @Test(arguments: Connection.allCases)
    func `one that could not close says so, and goes on saying it`(connection: Connection) async throws {
        let folder = try TemporaryFolder()
        let database = try await SightDatabase.open(at: folder.file("Sight.sqlite"))
        let held = Held()
        let hold: @Sendable (Database) throws -> Void = { connection in
            held.statement = try connection.makeStatement(sql: "SELECT count(*) FROM metric_series")
        }
        switch connection {
        case .writer: try await database.pool.writeWithoutTransaction(hold)
        case .reader: try await database.pool.read(hold)
        }
        #expect(held.statement != nil)
        #expect(!database.close())
        #expect(database.isClosed, "nothing begins any more all the same")
        #expect(!database.close())
        held.statement = nil
        #expect(!database.close())
    }

    @Test func `two that close it at once hear the same`() async throws {
        let folder = try TemporaryFolder()
        let database = try await SightDatabase.open(at: folder.file("Sight.sqlite"))
        let (isReading, mayEnd) = (AsyncStream<Void>.makeStream(), DispatchSemaphore(value: 0))
        let held = Held()
        let reading = Task {
            try await database.pool.read { connection in
                held.statement = try connection.makeStatement(sql: "SELECT count(*) FROM metric_series")
                isReading.continuation.finish()
                mayEnd.wait()
            }
        }
        for await _ in isReading.stream {}
        let answers = Mutex<[Bool]>([])
        let closers = DispatchGroup()
        for _ in 0 ..< 2 {
            DispatchQueue(label: "closer").async(group: closers) {
                let isClosed = database.close()
                answers.withLock { $0.append(isClosed) }
            }
        }
        let early = answers.withLock(\.self)
        #expect(early.isEmpty, "both wait for the read")
        mayEnd.signal()
        try await reading.value
        await withCheckedContinuation { continuation in
            closers.notify(queue: DispatchQueue(label: "closed")) { continuation.resume() }
        }
        let said = answers.withLock(\.self)
        #expect(said == [false, false])
        held.statement = nil
    }
}
