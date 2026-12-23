// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightActorsSessions
import SightFlows
@testable import SightStore
import Testing

/// What a write of an answer that was cut off leaves: what was there before it, or what is there after it. Each test
/// cuts the log inside the write, at every page of it and part-way through one, and opens what is left.
struct ProgramAnswerCrashTests {
    /// A frame of the log: its header and one page.
    private static let frame = 24 + 4096

    /// Empties the log and lets it grow, so that what is written next is in it alone. Returns where it starts.
    private static func holdLog(_ fixture: AnswerFixture) async throws -> Int {
        try await fixture.flows.pool.writeWithoutTransaction { connection in
            try connection.execute(sql: "PRAGMA wal_autocheckpoint = 0")
            _ = try connection.checkpoint(.truncate)
        }
        return try CrashTests.walSize(fixture.flows.database.url)
    }

    /// Opens a copy with the log cut to `length` bytes, and returns its answers.
    private static func answers(
        _ fixture: AnswerFixture,
        cutAt length: Int,
        in folder: TemporaryFolder
    ) async throws -> [ProgramSignature: PersonsAnswer] {
        let copy = try CrashTests.copy(
            fixture.flows.database.url,
            walLength: length,
            to: folder,
            name: "cut-\(length).sqlite"
        )
        let database = try await SightDatabase.open(at: copy)
        defer { database.close() }
        let isWhole = try await database.pool.read { try String.fetchAll($0, sql: "PRAGMA integrity_check") == ["ok"] }
        #expect(isWhole, "cut at byte \(length)")
        return try await #require(ProgramAnswerStore(database: database, build: "1")).answers()
    }

    /// Where a log of one write is cut: before its first frame, at the end of each, and inside each. The last one
    /// holds the commit.
    private static func cuts(_ start: Int, _ end: Int) -> [Int] {
        let first = start == 0 ? 32 : start
        let ends = stride(from: first, to: end, by: frame)
        return [start] + ends.map(\.self) + ends.map { $0 + 100 } + [end - 1]
    }

    @Test func `an answer that was being replaced is the old one or the new one`() async throws {
        let fixture = try await AnswerFixture.make()
        try await fixture.fill(0 ..< 200, .app)
        try await fixture.store.keep(.agent, for: AnswerFixture.program(7))
        let before = try await fixture.store.answers()
        let start = try await Self.holdLog(fixture)
        try await fixture.store.keep(.bot, for: AnswerFixture.program(7))
        let after = try await fixture.store.answers()
        let end = try CrashTests.walSize(fixture.flows.database.url)
        #expect(before != after && end > start)

        let folder = try TemporaryFolder()
        for cut in Self.cuts(start, end) {
            #expect(try await Self.answers(fixture, cutAt: cut, in: folder) == before, "cut at byte \(cut) of \(end)")
        }
        #expect(try await Self.answers(fixture, cutAt: end, in: folder) == after)
    }

    /// An erase that was cut off took every answer or none, never some. Where it took them, the files are rebuilt when
    /// they are opened, since the mark that says so was written with it.
    @Test func `an erase takes every answer or none`() async throws {
        let rebuilds = Rebuilds()
        let fixture = try await AnswerFixture.make(rebuild: rebuilds.run)
        try await fixture.fill(0 ..< 200, .app)
        let before = try await fixture.store.answers()
        #expect(before.count == 200)
        let start = try await Self.holdLog(fixture)
        rebuilds.fail(.SQLITE_IOERR)
        #expect(try await fixture.store.eraseAll() == .failed(.other))
        let end = try CrashTests.walSize(fixture.flows.database.url)
        #expect(end - start > 2 * Self.frame, "the erase wrote several pages")

        let folder = try TemporaryFolder()
        for cut in Self.cuts(start, end) {
            #expect(try await Self.answers(fixture, cutAt: cut, in: folder) == before, "cut at byte \(cut) of \(end)")
        }
        #expect(try await Self.answers(fixture, cutAt: end, in: folder) == [:])
        let left = try AnswerFixture.copies(of: "com.example.helper-", in: folder.file("cut-\(end).sqlite"))
        #expect(left == (0, 0))
    }
}
