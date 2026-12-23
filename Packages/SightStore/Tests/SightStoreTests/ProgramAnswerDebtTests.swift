// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightActorsSessions
import SightFlows
@testable import SightStore
import Synchronization
import Testing

/// The clean-up that a take-back, a changed answer and an erase owe: when it is marked, when it is paid, and that an
/// answer which is gone never has a copy in the files with nothing saying so (store.md §16).
struct ProgramAnswerDebtTests {
    private static let gone = "com.example.helper-7"

    /// Answers about programs 1 to 9, with the log emptied as the caller says.
    private static func answered(_ emptyLog: @escaping ProgramAnswerStore.EmptyLog) async throws -> AnswerFixture {
        let fixture = try await AnswerFixture.make(emptyLog: emptyLog)
        for number in 1 ... 9 {
            try await fixture.store.keep(.agent, for: AnswerFixture.program(number))
        }
        return fixture
    }

    /// How often the identifier of program 7 stands in the file and its log together.
    private static func copies(_ fixture: AnswerFixture) throws -> Int {
        let copies = try AnswerFixture.copies(of: gone, in: fixture.flows.database.url)
        return copies.file + copies.log
    }

    // MARK: - The mark

    @Test func `the mark is one row, and no other`() async throws {
        let fixture = try await AnswerFixture.make()
        try await fixture.flows.pool.write { connection in
            #expect(try !ProgramAnswerStore.owes(connection))
            for _ in 0 ..< 2 {
                try connection.execute(sql: StoreSQL.answersDebtOwed)
            }
            #expect(try ProgramAnswerStore.owes(connection))
            #expect(try Int.fetchAll(connection, sql: "SELECT id FROM program_answer_debt") == [1])
            let second = FlowsDatabase.refusal {
                try connection.execute(sql: "INSERT INTO program_answer_debt (id) VALUES (2)")
            }
            #expect(second?.message == "CHECK constraint failed: answer_debt_one")
        }
    }

    @Test func `what deletes nothing owes nothing`() async throws {
        let emptyings = Rebuilds(by: SightDatabase.truncateWAL)
        let fixture = try await Self.answered(emptyings.run)
        try await fixture.store.takeBack(AnswerFixture.program(10))
        #expect(emptyings.runs == 0, "nine first answers, and a take-back of none")
        #expect(try await !fixture.owes())

        try await fixture.store.takeBack(AnswerFixture.program(7))
        #expect(emptyings.runs == 1)
        #expect(try await !fixture.owes())
        #expect(try Self.copies(fixture) == 0)
    }

    /// To change an answer is to take the earlier one back. Its row is known here by a build nothing else has.
    @Test(arguments: PersonsAnswer.allCases)
    func `a changed answer leaves no copy of the earlier one, or says that a clean-up is owed`(
        answer: PersonsAnswer
    ) async throws {
        let emptyings = Rebuilds(by: SightDatabase.truncateWAL)
        let fixture = try await Self.answered(emptyings.run)
        let url = fixture.flows.database.url
        let build = "31415926535"
        let earlier = try #require(ProgramAnswerStore(database: fixture.flows.database, build: build))
        try await earlier.keep(.agent, for: AnswerFixture.program(10))
        let before = try AnswerFixture.copies(of: build, in: url)
        #expect(before.file + before.log > 0 && emptyings.runs == 0)

        try await fixture.store.keep(answer, for: AnswerFixture.program(10))
        #expect(emptyings.runs == 1)
        #expect(try await !fixture.owes())
        #expect(try AnswerFixture.copies(of: build, in: url) == (0, 0))

        emptyings.fail(.SQLITE_IOERR)
        try await fixture.store.keep(.bot, for: AnswerFixture.program(10))
        #expect(try await fixture.store.answers()[AnswerFixture.program(10)] == .bot, "it was changed all the same")
        #expect(try await fixture.owes())
    }

    /// Nothing went, so nothing is owed, and what was owed before stays so.
    @Test func `a refused change owes nothing`() async throws {
        let fixture = try await AnswerFixture.make()
        try await fixture.fill(0 ..< AnswerLimits.agentsAndBots, .agent)
        try await fixture.store.keep(.app, for: AnswerFixture.program(100))
        let kept = try await fixture.rows()
        let refusal = await AnswerFixture.refusal {
            try await fixture.store.keep(.agent, for: AnswerFixture.program(100))
        }
        #expect(refusal == .tooManyAgentsAndBots)
        #expect(try await !fixture.owes())
        #expect(try await fixture.rows() == kept)
    }

    // MARK: - What stops the payment

    /// The caller is told that the answer was taken back, which it was.
    @Test func `a take-back that could not be cleaned up after is paid by the next write`() async throws {
        let emptyings = Rebuilds(by: SightDatabase.truncateWAL)
        let fixture = try await Self.answered(emptyings.run)
        emptyings.fail(.SQLITE_IOERR)
        try await fixture.store.takeBack(AnswerFixture.program(7))
        #expect(try await fixture.store.answers()[AnswerFixture.program(7)] == nil)
        #expect(try await fixture.owes())
        #expect(try Self.copies(fixture) > 0, "it is still in the log")

        emptyings.fail(nil)
        try await fixture.store.keep(.app, for: AnswerFixture.program(1))
        #expect(try await !fixture.owes())
        #expect(try Self.copies(fixture) == 0)
        #expect(try await fixture.store.answers().count == 8)
    }

    @Test func `where it was never paid, the next opening pays, and keeps the other answers`() async throws {
        let fixture = try await Self.answered { _ in false }
        try await fixture.store.takeBack(AnswerFixture.program(7))
        #expect(try await fixture.owes())
        let kept = try await fixture.rows()
        fixture.flows.database.close()

        let database = try await SightDatabase.open(at: fixture.flows.database.url)
        #expect(try await !database.pool.read(ProgramAnswerStore.owes))
        let rows = try await database.pool.read { connection in
            try Row.fetchAll(connection, sql: "SELECT * FROM program_answer ORDER BY team_id, signing_id")
                .map { $0.databaseValues.map { String.fromDatabaseValue($0) ?? "\($0)" } }
        }
        #expect(rows == kept && rows.count == 8)
        database.close()
        #expect(try Self.copies(fixture) == 0)
    }

    /// Between the two, nothing is left to clean and the mark still stands: one clean-up too many, never one too few.
    @Test func `the mark is taken away only after the log is empty`() async throws {
        let fixture = try await Self.answered { connection in
            #expect(try SightDatabase.truncateWAL(connection))
            #expect(try ProgramAnswerStore.owes(connection))
            throw DatabaseError(resultCode: .SQLITE_INTERRUPT)
        }
        try await fixture.store.takeBack(AnswerFixture.program(7))
        #expect(try await fixture.owes())
        #expect(try Self.copies(fixture) == 0)
        fixture.flows.database.close()
        let database = try await SightDatabase.open(at: fixture.flows.database.url)
        defer { database.close() }
        #expect(try await !database.pool.read(ProgramAnswerStore.owes))
    }

    /// Another process that reads the database keeps the old pages where they are.
    @Test func `while another process reads, the clean-up stays owed`() async throws {
        let fixture = try await Self.answered(SightDatabase.truncateWAL)
        let reader = try DatabasePool(path: fixture.flows.database.url.path(percentEncoded: false))
        var snapshot: DatabaseSnapshot? = try reader.makeSnapshot()
        _ = try await snapshot?.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM program_answer") }
        try await fixture.store.takeBack(AnswerFixture.program(7))
        #expect(try await fixture.owes())

        snapshot = nil
        try reader.close()
        #expect(try await fixture.store.eraseAll() == .done)
        #expect(try await !fixture.owes())
        #expect(try Self.copies(fixture) == 0)
    }

    /// The database refuses every statement of a cancelled task, so the clean-up must not be one of the caller's.
    @Test func `a caller that is cancelled during the clean-up does not stop it`() async throws {
        let caller = Mutex<Task<Void, any Error>?>(nil)
        let fixture = try await Self.answered { connection in
            caller.withLock { $0?.cancel() }
            return try SightDatabase.truncateWAL(connection)
        }
        let store = fixture.store
        let isKnown = AsyncStream.makeStream(of: Void.self)
        let task = Task {
            for await _ in isKnown.stream {}
            try await store.takeBack(AnswerFixture.program(7))
        }
        caller.withLock { $0 = task }
        isKnown.continuation.finish()
        try await task.value
        #expect(task.isCancelled)
        #expect(try await !fixture.owes())
        #expect(try Self.copies(fixture) == 0)
    }

    // MARK: - The other mark

    /// The mark of store.md §15.8 asks for the whole file to be rebuilt, and is someone else's to pay.
    @Test func `neither mark pays the other's debt`() async throws {
        let emptyings = Rebuilds(by: SightDatabase.truncateWAL)
        let fixture = try await Self.answered(emptyings.run)
        let database = fixture.flows.database
        try await database.pool.write { connection in
            try SightDatabase.oweCompaction(connection, for: .cleared)
            database.debt.withLock { $0.owe(.cleared) }
        }
        try await fixture.store.takeBack(AnswerFixture.program(7))
        #expect(try await !fixture.owes())
        #expect(try await database.pool.read(SightDatabase.owedCompaction) == .cleared)

        emptyings.fail(.SQLITE_IOERR)
        try await fixture.store.takeBack(AnswerFixture.program(8))
        #expect(await database.compact(by: SightDatabase.rebuild) == .done)
        #expect(try await fixture.owes())
    }

    // MARK: - No copy, whatever the pages

    /// Without the clean-up most short runs leave no copy: of the first 51 seeds, 13 do. These three do, after 33, 31
    /// and 14 of their steps, and in the last a changed answer leaves the first one (macOS 27.2; how pages are packed
    /// is SQLite's to change). `SIGHT_MEASURE=answers` runs many more.
    @Test(arguments: [UInt64(1), 12, 40])
    func `nothing leaves a copy of any answer that is gone, however the pages were packed`(
        seed: UInt64
    ) async throws {
        let fixture = try await AnswerFixture.make()
        var (takenBack, changed) = (0, 0)
        try await ManyAnswers(seed: seed, steps: 400).play(on: fixture) { left in
            takenBack += left.isTakeBack ? 1 : 0
            changed += left.isTakeBack ? 0 : 1
            #expect(left.gone == 0 && left.spare >= 0, "\(left)")
        }
        #expect(takenBack > 50 && changed > 25, "\(takenBack) taken back, \(changed) changed")
        #expect(try await !fixture.owes())
    }
}
