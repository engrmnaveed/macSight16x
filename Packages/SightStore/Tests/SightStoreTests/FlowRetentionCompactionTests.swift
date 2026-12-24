// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import Testing

/// That what the day's deletions leave in the unused parts of the file goes too, and when (store.md §15.11).
/// The limit is a ceiling for a test that hangs, not a time the tests are held to.
@Suite(.timeLimit(.minutes(25)))
struct FlowRetentionCompactionTests {
    private static let interval = FlowStore.compactionInterval

    /// `FlowRows.start` is the second day of one of the thirty that are counted from 1970.
    @Test func `the files are rebuilt once in thirty days, when anything is old enough to have gone`() async throws {
        let clock = HandClock()
        let rebuilds = Rebuilds()
        let fixture = try await FlowStoreFixture.make(clock: clock, rebuild: rebuilds.run)
        try await fixture.open([MadeFlow.seen(1, at: 0).ended(at: 1)])
        for day in [0.0, 15, 28, 29] {
            try await fixture.runDay(at: day * FlowStoreFixture.day)
            #expect(await fixture.store.compaction == .notOwed, "nothing has gone yet, on day \(day)")
        }
        for day in 30 ... 58 {
            try await fixture.runDay(at: Double(day) * FlowStoreFixture.day)
        }
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 0)
        #expect(await fixture.store.compaction == .notOwed)

        for (day, runs) in [(59.0, 1), (89, 2)] {
            try await fixture.runDay(at: day * FlowStoreFixture.day)
            #expect(await fixture.store.compaction == .owed)
            let mark = try await fixture.flows.pool.read(SightDatabase.owedCompaction)
            #expect(mark == .aged, "a crash does not lose it")
            #expect(await eventually { clock.waiting == [Self.interval] })
            #expect(rebuilds.runs == runs - 1, "not at once")
            clock.advance(by: Self.interval)
            #expect(await eventually { await fixture.store.compaction == .notOwed })
            #expect(rebuilds.runs == runs)
            for later in [1.0, 28] {
                try await fixture.runDay(at: (day + later) * FlowStoreFixture.day)
                #expect(await fixture.store.compaction == .notOwed, "\(later) days after")
            }
        }
    }

    /// The day's deletions write over what they delete, but not over the copies of it that SQLite left when it moved
    /// rows.
    @Test func `after it no byte of what went is in the files`() async throws {
        let clock = HandClock()
        let fixture = try await FlowStoreFixture.make(clock: clock)
        for batch in try LongDay(fixture, othersLater: 30).batches(6000) {
            try await fixture.store.write(batch)
        }
        try await fixture.runDay(at: 35 * FlowStoreFixture.day)
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 1200, "those of one app in two went")
        #expect(try await fixture.number("SELECT count(*) FROM destination") == 1201)
        await fixture.flows.database.emptyLog()
        #expect(try LongDay.copies(in: fixture).file.addresses > 0)
        #expect(await eventually { clock.waiting == [Self.interval] })
        clock.advance(by: Self.interval)
        #expect(await eventually { await fixture.store.compaction == .notOwed })
        let after = try LongDay.copies(in: fixture)
        #expect(after.file == .none && after.log == .none)
    }

    /// A day's work that is cut off before its last step has not said that the day is done, so it asks again.
    @Test func `a day that fails at its last step owes none until it is done`() async throws {
        let fixture = try await FlowStoreFixture.make(clock: HandClock())
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: """
            CREATE TRIGGER fails BEFORE UPDATE OF retained_on ON flow_progress WHEN NEW.retained_on % 86400 = 0
            BEGIN SELECT RAISE(ABORT, 'made up'); END
            """)
        }
        let time = 35 * FlowStoreFixture.day
        await #expect(throws: FlowSinkError.self) { try await fixture.store.runJobs(at: Made.time(time)) }
        #expect(await fixture.store.compaction == .notOwed)
        #expect(try await fixture.flows.pool.read(SightDatabase.owedCompaction) == nil)
        try await fixture.flows.pool.write { try $0.execute(sql: "DROP TRIGGER fails") }
        try await fixture.runDay(at: time + 1200)
        #expect(await fixture.store.compaction == .owed)
    }
}
