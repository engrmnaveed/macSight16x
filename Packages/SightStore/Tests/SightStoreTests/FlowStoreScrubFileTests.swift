// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
@testable import SightStore
import Testing

/// What the database's files hold after far ends were cleared: not their bytes either (store.md §15.8).
/// The limit is a ceiling for a test that hangs, not a time the tests are held to.
@Suite(.timeLimit(.minutes(25)))
struct FlowStoreScrubFileTests {
    private static let browser = Made.appKey("/Applications/Browser.app")

    private static func played(
        _ day: LongDay.Browser,
        _ count: Int,
        in fixture: FlowStoreFixture
    ) async throws {
        for batch in try LongDay(fixture, day).batches(count) {
            try await fixture.store.write(batch)
        }
    }

    @Test func `after a scrub neither the file nor its log holds a byte of where the browser went`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await Self.played(.knownLate, 6000, in: fixture)
        let before = try LongDay.copies(in: fixture)
        #expect(before.file.hosts > 0 && before.file.addresses > 0 && before.log.addresses > 0, "\(before)")
        let result = try await fixture.store.scrubFarEnds(of: [Self.browser])
        #expect(result == FlowScrubResult(connections: 4800, compaction: .done))
        let after = try LongDay.copies(in: fixture)
        #expect(after.file == .none)
        #expect(after.log == .none)
        #expect(try await fixture.rows("PRAGMA integrity_check") == [["ok"]])
        #expect(try await fixture.rows("SELECT count(*) FROM destination") == [["1201"]], "the other app's stay")
    }

    /// The revision itself leaves nothing in the log. What it may leave in an unused part of a page goes with the
    /// compaction it owes.
    @Test func `revisions to a browser leave no byte of where it went once the owed compaction ran`() async throws {
        let clock = HandClock()
        let fixture = try await FlowStoreFixture.make(clock: clock)
        try await Self.played(.revised, 6000, in: fixture)
        #expect(try LongDay.copies(in: fixture).log == .none)
        #expect(await fixture.store.compaction == .owed)
        #expect(await eventually { !clock.waiting.isEmpty })
        clock.advance(by: FlowStore.compactionInterval)
        #expect(await eventually { await fixture.store.compaction == .notOwed })
        let after = try LongDay.copies(in: fixture)
        #expect(after.file == .none)
        #expect(after.log == .none)
        #expect(try await fixture.rows("SELECT count(*) FROM flow WHERE remote_unknown = 3") == [["4800"]])
        #expect(try await fixture.rows("PRAGMA integrity_check") == [["ok"]])
    }

    /// The day's work finds the copy by one that was read, and nobody waits for it. The compaction comes by itself.
    @Test func `what the day's work clears leaves the files once its compaction ran`() async throws {
        let clock = HandClock()
        let fixture = try await FlowStoreFixture.make(clock: clock)
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        try await Self.played(.unread, 6000, in: fixture)
        #expect(try LongDay.copies(in: fixture).file != .none)
        let read = try MadeFlow.seen(2, at: 7000, to: 2, MadeProgram.copy.forSystem(4300))
        try await fixture.write(read.opened(fixture.looks, farEndNotKept: true))
        try await fixture.runDay(at: 7200)
        #expect(try LongDay.copies(in: fixture).log == .none)
        #expect(await fixture.store.compaction == .owed)
        #expect(await eventually { clock.waiting == [FlowStore.compactionInterval] })
        clock.advance(by: FlowStore.compactionInterval)
        #expect(await eventually { await fixture.store.compaction == .notOwed })
        let after = try LongDay.copies(in: fixture)
        #expect(after.file == .none)
        #expect(after.log == .none)
        #expect(try await fixture.rows("SELECT count(*) FROM flow WHERE remote_unknown = 3") == [["4801"]])
        #expect(try await fixture.rows("SELECT count(*) FROM destination") == [["1201"]], "macOS's own stay")
    }

    /// Another process that reads the database keeps the old pages where they are. The store says so, and tries again.
    @Test func `a scrub while another process reads says that the files could not be rebuilt`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await Self.played(.knownLate, 500, in: fixture)
        let reader = try DatabasePool(path: fixture.flows.database.url.path(percentEncoded: false))
        var snapshot: DatabaseSnapshot? = try reader.makeSnapshot()
        _ = try await snapshot?.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM flow") }
        let held = try await fixture.store.scrubFarEnds(of: [Self.browser])
        #expect(held == FlowScrubResult(connections: 400, compaction: .failed(.busy)))
        #expect(try await fixture.rows("SELECT count(*) FROM flow WHERE host = '\(LongDay.host)'") == [["0"]])
        #expect(await fixture.store.compaction == .failed(.busy))

        snapshot = nil
        try reader.close()
        #expect(await fixture.store.compactIfOwed() == .done)
        let after = try LongDay.copies(in: fixture)
        #expect(after.file == .none)
        #expect(after.log == .none)
    }
}
