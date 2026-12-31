// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightActorsSessions
import SightFlows
@testable import SightStore
import SightVitals
import Testing

/// Erasing the person's answers: what goes with it, what stays, and what reaches the answers from elsewhere, which is
/// nothing (store.md §16).
struct ProgramAnswerEraseTests {
    /// A team and part of an identifier that stand nowhere else in a database, so its bytes can be searched for them.
    private static let team = "ONLYANSWER"
    private static let part = "said-only-of-this-program"

    /// A made-up program, one for each number, with an identifier of one of five lengths.
    private static func program(_ number: Int) throws -> ProgramSignature {
        let end = String(repeating: "x", count: [0, 5, 60, 150, 190][number % 5])
        return try #require(ProgramSignature(
            storedTeam: team,
            storedIdentifier: "com.example.\(number).\(part)\(end)"
        ))
    }

    /// Keeps answers about 200 programs, changes some and takes some back, in an order that packs the pages anew.
    private static func answered(_ fixture: AnswerFixture) async throws {
        for step in 0 ..< 200 {
            try await fixture.store.keep(.app, for: program(step * 77 % 200))
        }
        for step in stride(from: 0, to: 200, by: 3) {
            try await fixture.store.keep(step < 90 ? .agent : .app, for: program(step))
        }
        for step in stride(from: 0, to: 200, by: 5) {
            try await fixture.store.takeBack(program(step))
        }
    }

    private static func copies(_ fixture: AnswerFixture) throws -> [Int] {
        try [team, part].flatMap { text in
            let copies = try AnswerFixture.copies(of: text, in: fixture.flows.database.url)
            return [copies.file, copies.log]
        }
    }

    // MARK: - Erasing

    @Test func `erasing leaves no answer in the table, and no byte of one in the file or its log`() async throws {
        let fixture = try await AnswerFixture.make()
        try await Self.answered(fixture)
        #expect(try await fixture.store.answers().count == 160)
        let before = try Self.copies(fixture)
        #expect(before[0] >= 160 && before[2] >= 160, "\(before)")
        #expect(try await fixture.store.eraseAll() == .done)
        #expect(try await fixture.store.answers() == [:])
        #expect(try Self.copies(fixture) == [0, 0, 0, 0])

        try await fixture.store.keep(.agent, for: Self.program(1))
        #expect(try await fixture.store.answers() == [Self.program(1): .agent], "the table takes answers as before")
    }

    @Test func `where the files could not be cleaned it says so, and the next open cleans them`() async throws {
        let failures: [(ResultCode, FlowCompactionFailure)] = [
            (.SQLITE_FULL, .noRoom), (.SQLITE_BUSY, .busy), (.SQLITE_IOERR, .other),
        ]
        for (code, failure) in failures {
            let emptyings = Rebuilds(by: SightDatabase.truncateWAL)
            let fixture = try await AnswerFixture.make(emptyLog: emptyings.run)
            try await Self.answered(fixture)
            emptyings.fail(code)
            #expect(try await fixture.store.eraseAll() == .failed(failure))
            #expect(try await fixture.store.answers() == [:], "the table is empty all the same")
            #expect(try await fixture.owes())
            fixture.flows.database.close()
            let database = try await SightDatabase.open(at: fixture.flows.database.url)
            #expect(database.compactionAtStart == .notOwed, "the whole file is not rebuilt for it")
            #expect(try await !database.pool.read(ProgramAnswerStore.owes))
            database.close()
            #expect(try Self.copies(fixture) == [0, 0, 0, 0])
        }
    }

    @Test func `it can be asked for again after it could not clean the files`() async throws {
        let emptyings = Rebuilds(by: SightDatabase.truncateWAL)
        let fixture = try await AnswerFixture.make(emptyLog: emptyings.run)
        try await Self.answered(fixture)
        emptyings.fail(.SQLITE_FULL)
        #expect(try await fixture.store.eraseAll() == .failed(.noRoom))
        emptyings.fail(nil)
        #expect(try await fixture.store.eraseAll() == .done)
        #expect(try Self.copies(fixture) == [0, 0, 0, 0])
        #expect(try await !fixture.owes())
        #expect(try await fixture.store.eraseAll() == .notOwed, "there was nothing to erase, and nothing to clean")
    }

    // MARK: - What stays

    @Test func `it leaves the vitals and the connections as they were`() async throws {
        let fixture = try await AnswerFixture.make(withGraph: true)
        try await fixture.flows.pool.write { try MigrationTests.sampleRows["metrics-1"]?.insert($0) }
        let before = try await fixture.flows.pool.read(MigrationTests.contents)
        try await fixture.store.keep(.agent, for: Self.program(1))
        #expect(try await fixture.store.eraseAll() == .done)
        #expect(try await fixture.flows.pool.read(MigrationTests.contents) == before)
    }

    /// An answer is a setting and no activity.
    @Test func `clearing a browser, a compaction and erasing the vitals leave every answer`() async throws {
        let fixture = try await AnswerFixture.make()
        let flows = FlowStore(database: fixture.flows.database, clock: HandClock())
        try await flows.scrubFarEnds(of: Made.unrelated)
        let run = try await flows.openRun(FlowStoreFixture.exactRun)
        let browser = try Made.app("/Applications/Browser.app", process: Made.process(4242))
        try await flows.write(FlowBatch(changes: [MadeFlow.exact(1, browser).opened(run)]))
        try await fixture.store.keep(.agent, for: Self.program(1))
        try await fixture.store.keep(.app, for: Self.program(2))
        let kept = try await fixture.rows()

        let scrubbed = try await flows.scrubFarEnds(of: [Made.appKey("/Applications/Browser.app")])
        #expect(scrubbed == FlowScrubResult(connections: 1, compaction: .done))
        #expect(try await fixture.rows() == kept)
        let vitals = MetricsStore(database: fixture.flows.database, clock: fixture.clock)
        #expect(try await vitals.eraseAll() == .erased)
        #expect(try await fixture.rows() == kept)
    }

    /// Answers of 1970 and of now, and vitals past every age the store keeps them to.
    @Test func `deleting old vitals leaves every answer, however old`() async throws {
        let fixture = try await AnswerFixture.make()
        try await fixture.fill(1 ..< 40, .agent)
        try await fixture.store.keep(.app, for: Self.program(1))
        let kept = try await fixture.rows()
        #expect(kept.count == 40 && kept.contains { $0[3] == "0.0" })

        let now = Int64(Made.time(0).timeIntervalSince1970) / 86400 * 86400
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: JobTests.insertSeries)
            for days in [Int64(1), 4000] {
                try connection.execute(
                    sql: "INSERT INTO metric_1h VALUES (1, ?, 1, 1, 1, 1, 1, 0, 0)",
                    arguments: [now - days * 86400]
                )
            }
            try connection.execute(
                sql: "UPDATE metric_progress SET retention_reference = ?, downsampled_through = ?",
                arguments: [now, now]
            )
        }
        let vitals = MetricsStore(database: fixture.flows.database, clock: fixture.clock)
        _ = try await vitals.loadedProgress()
        try await vitals.retainIfDue(at: now)
        let hours = try await fixture.flows.pool.read { try Int64.fetchAll($0, sql: "SELECT start FROM metric_1h") }
        #expect(hours == [now - 86400], "the old hour went")
        #expect(try await fixture.rows() == kept)
    }
}
