// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
@testable import SightStore
import Testing

/// What the store tells its caller when it kept nothing: refused, failed, or not open (store.md §15.7).
struct FlowStoreErrorTests {
    @Test func `a rule a CHECK holds is a refusal, as one of the writer's own is`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow()
        try await fixture.write(flow.opened(fixture.looks))
        // The writer has no rule of its own against a second open row: the index has.
        await #expect(throws: FlowSinkError.refused) { try await fixture.write(flow.opened(fixture.looks)) }
        await #expect(throws: FlowSinkError.refused) { try await fixture.write(MadeFlow(2).updated()) }
        try await fixture.write(MadeFlow(2).opened(fixture.looks))
    }

    @Test func `a full disk is a failed write, and the same batch is written once there is room`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let changes = try (1 ... 200).map { try MadeFlow(UInt8($0)).opened(fixture.looks) }
        let before = try await fixture.contents()
        try await fixture.flows.pool.write { connection in
            let pages = try Int.fetchOne(connection, sql: "PRAGMA page_count") ?? 0
            try connection.execute(sql: "PRAGMA max_page_count = \(pages)")
        }
        await #expect(throws: FlowSinkError.writeFailed) {
            try await fixture.store.write(FlowBatch(changes: changes))
        }
        #expect(try await fixture.contents() == before)
        try await fixture.flows.pool.write { try $0.execute(sql: "PRAGMA max_page_count = 1000000") }
        try await fixture.store.write(FlowBatch(changes: changes))
        #expect(try await fixture.records().count == 200)
    }

    @Test func `every kind of failure is told apart`() {
        let cases: [(any Error, FlowSinkError)] = [
            (DatabaseError(resultCode: .SQLITE_CONSTRAINT), .refused),
            (DatabaseError(resultCode: .SQLITE_CONSTRAINT_CHECK), .refused),
            (DatabaseError(resultCode: .SQLITE_CONSTRAINT_FOREIGNKEY), .refused),
            (DatabaseError(resultCode: .SQLITE_CONSTRAINT_DATATYPE), .refused),
            (FlowValueRefusal.timeNotFinite, .refused),
            (DatabaseError(resultCode: .SQLITE_FULL), .writeFailed),
            (DatabaseError(resultCode: .SQLITE_IOERR), .writeFailed),
            (DatabaseError(resultCode: .SQLITE_BUSY), .writeFailed),
            (DatabaseError(resultCode: .SQLITE_CORRUPT), .writeFailed),
            (FlowRowRefusal.malformed, .writeFailed),
            (CancellationError(), .writeFailed),
        ]
        for (error, expected) in cases {
            #expect(FlowStore.sinkError(error, "test") == expected, "\(error)")
        }
        for refusal in FlowRefusal.allCases {
            #expect(FlowStore.sinkError(refusal, "test") == .refused)
        }
    }

    @Test func `a closed store is not open, for every write and every read`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let store = fixture.store
        fixture.flows.database.close()
        await #expect(throws: FlowSinkError.notOpen) { try await store.openRun(FlowStoreFixture.looksRun) }
        await #expect(throws: FlowSinkError.notOpen) { try await store.scrubFarEnds(of: [Made.appKey()]) }
        await #expect(throws: FlowSinkError.notOpen) { try await fixture.write(MadeFlow().opened(fixture.looks)) }

        let day = Made.time(0) ..< Made.time(86400)
        let reads: [@Sendable () async throws -> Void] = [
            { _ = try await store.changes(after: 0, limit: 1) },
            { _ = try await store.connections(.all, firstSeenIn: day, limit: 1) },
            { _ = try await store.openConnections() },
            { _ = try await store.unfinishedRuns() },
            { _ = try await store.latestRun(of: .sampling) },
            { _ = try await store.observation(over: day) },
            { _ = try await store.session(SessionID()) },
            { _ = try await store.sessions(during: day, limit: 1) },
        ]
        for read in reads {
            await #expect(throws: FlowReadError.unavailable) { try await read() }
        }
    }

    @Test func `a table that cannot be read is a failed read, never an empty page`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.flows.pool.write { try $0.execute(sql: "ALTER TABLE flow RENAME TO flow_moved") }
        await #expect(throws: FlowReadError.readFailed) { try await fixture.store.changes(after: 0, limit: 1) }
    }
}
