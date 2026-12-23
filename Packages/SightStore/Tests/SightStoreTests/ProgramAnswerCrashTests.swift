// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightActorsSessions
import SightFlows
@testable import SightStore
import Testing

/// What a change to the answers that was cut off leaves: the answers as they were, or those after it with a clean-up
/// marked as owed. Each test cuts the log at every page of the change and of its clean-up, and part-way through each,
/// and opens what is left.
struct ProgramAnswerCrashTests {
    /// A frame of the log: its header and one page.
    private static let frame = 24 + 4096

    private typealias Answers = [ProgramSignature: PersonsAnswer]

    /// A store of 200 answers, and what empties its log.
    private static func answered() async throws -> (fixture: AnswerFixture, emptyings: Rebuilds<Bool>) {
        let emptyings = Rebuilds(by: SightDatabase.truncateWAL)
        let fixture = try await AnswerFixture.make(emptyLog: emptyings.run)
        try await fixture.fill(0 ..< 200, .app)
        return (fixture, emptyings)
    }

    /// Whether a database says that a clean-up is owed, before Sight opens it.
    private static func owes(_ url: URL) async throws -> Bool {
        let queue = try DatabaseQueue(path: url.path(percentEncoded: false))
        defer { try? queue.close() }
        return try await queue.read(ProgramAnswerStore.owes)
    }

    /// Opens a database, and returns its answers. Nothing is owed once it is open.
    private static func answers(_ url: URL) async throws -> Answers {
        let database = try await SightDatabase.open(at: url)
        defer { database.close() }
        let isWhole = try await database.pool.read { try String.fetchAll($0, sql: "PRAGMA integrity_check") == ["ok"] }
        #expect(isWhole)
        #expect(try await !database.pool.read(ProgramAnswerStore.owes))
        return try await #require(ProgramAnswerStore(database: database, build: "1")).answers()
    }

    /// Where a log is cut: before its first frame, at the end of each, inside each, and not at all.
    private static func cuts(_ start: Int, _ end: Int) -> [Int] {
        let first = start == 0 ? 32 : start
        let ends = stride(from: first, to: end, by: frame)
        return [start] + ends.map(\.self) + ends.map { $0 + 100 } + [end - 1, end]
    }

    /// The answers before a change and after it, and how many of the logs that were cut had the mark.
    private struct Seen {
        let before: Answers
        let after: Answers
        let owed: Int
    }

    /// Makes a change, stops its clean-up where the log would be emptied, and cuts the log everywhere before that.
    /// Every copy has the answers of before, or those of after and the mark. If it had the mark, then `gone`, a text
    /// that only what the change took away has, stands nowhere in its files once it was opened.
    private static func cutEverywhere(
        _ fixture: AnswerFixture,
        _ emptyings: Rebuilds<Bool>,
        gone: String,
        _ change: (ProgramAnswerStore) async throws -> Void
    ) async throws -> Seen {
        let url = fixture.flows.database.url
        let before = try await fixture.store.answers()
        // Emptied and then left to grow, the log holds the change alone.
        try await fixture.flows.pool.writeWithoutTransaction { connection in
            try connection.execute(sql: "PRAGMA wal_autocheckpoint = 0")
            _ = try connection.checkpoint(.truncate)
        }
        let start = try CrashTests.walSize(url)
        emptyings.fail(.SQLITE_IOERR)
        try await change(fixture.store)
        let after = try await fixture.store.answers()
        let end = try CrashTests.walSize(url)
        #expect(before != after && end > start)

        let folder = try TemporaryFolder()
        var owed: [Bool] = []
        for (index, cut) in cuts(start, end).enumerated() {
            let said: Comment = "cut at byte \(cut) of \(end)"
            let seen = try CrashTests.copy(url, walLength: cut, to: folder, name: "seen-\(index).sqlite")
            let copy = try CrashTests.copy(url, walLength: cut, to: folder, name: "cut-\(index).sqlite")
            let owes = try await owes(seen)
            #expect(try await answers(copy) == (owes ? after : before), said)
            let copies = try AnswerFixture.copies(of: gone, in: copy)
            #expect(owes == (copies == (0, 0)), said)
            owed.append(owes)
        }
        #expect(owed.first == false && owed.last == true, "nothing of it, and all of it")
        return Seen(before: before, after: after, owed: owed.count { $0 })
    }

    /// The earlier answer's row is known by a build that no other has.
    @Test func `a changed answer is the old one, or the new one with a clean-up owed`() async throws {
        let (fixture, emptyings) = try await Self.answered()
        let build = "31415926535"
        let earlier = try #require(ProgramAnswerStore(database: fixture.flows.database, build: build))
        try await earlier.keep(.agent, for: AnswerFixture.program(150))
        let seen = try await Self.cutEverywhere(fixture, emptyings, gone: build) { store in
            try await store.keep(.bot, for: AnswerFixture.program(150))
        }
        #expect(seen.before.count == 200)
        #expect(seen.after == seen.before.merging([AnswerFixture.program(150): .bot]) { $1 })
        #expect(seen.owed > 4, "cut in the clean-up too")
    }

    @Test func `a take-back leaves the answer whole, or says that a clean-up is owed`() async throws {
        let (fixture, emptyings) = try await Self.answered()
        let gone = "com.example.helper-150"
        let seen = try await Self.cutEverywhere(fixture, emptyings, gone: gone) { store in
            try await store.takeBack(AnswerFixture.program(150))
        }
        #expect(seen.before.count == 200)
        #expect(seen.after == seen.before.filter { $0.key != AnswerFixture.program(150) })
        #expect(seen.owed > 4, "cut in the clean-up too")
    }

    /// An erase that was cut off took every answer or none, never some.
    @Test func `an erase takes every answer or none`() async throws {
        let (fixture, emptyings) = try await Self.answered()
        let gone = "com.example.helper-"
        let seen = try await Self.cutEverywhere(fixture, emptyings, gone: gone) { store in
            let erased = try await store.eraseAll()
            #expect(erased == .failed(.other))
        }
        #expect(seen.before.count == 200 && seen.after == [:])
    }
}
