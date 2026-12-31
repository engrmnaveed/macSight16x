// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
@testable import SightStore
import Synchronization
import Testing

/// What the store tells its caller when it kept nothing: refused, failed, or not open (store.md §15.7).
struct FlowStoreErrorTests {
    private final class Lines: Sendable {
        private let recorded = Mutex<[FlowWriteLog.Line]>([])

        var log: FlowWriteLog {
            FlowWriteLog { [self] _, line in recorded.withLock { $0.append(line) } }
        }

        var all: [FlowWriteLog.Line] {
            recorded.withLock(\.self)
        }
    }

    @Test func `the refusal of a run names its rule and a missing list stays silent`() async throws {
        let lines = Lines()
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(
            database: flows.database, classifier: MadeServices.classifier, clock: HandClock(), writeLog: lines.log
        )
        let run = try FlowRun(capabilities: .demo, started: Made.time(0), streamOffset: 0, offsetSettled: true)
        await #expect(throws: FlowSinkError.browsersNotNamed) { try await store.openRun(run) }
        await #expect(throws: FlowSinkError.browsersNotNamed) { try await store.write(FlowBatch()) }
        #expect(lines.all.isEmpty)
        try await store.scrubFarEnds(of: Made.unrelated)
        await #expect(throws: FlowSinkError.refused) { try await store.openRun(run) }
        #expect(lines.all == [.refused(.demoSource)])
    }

    @Test func `a refused batch names its missing run without writing the earlier change`() async throws {
        let lines = Lines()
        let fixture = try await FlowStoreFixture.make(writeLog: lines.log)
        let batch = try FlowBatch(changes: [
            MadeFlow().opened(fixture.looks), MadeFlow(2).opened(FlowRunID(rawValue: 99)),
        ])
        await #expect(throws: FlowSinkError.refused) { try await fixture.store.write(batch) }
        #expect(lines.all == [.refused(.unknownRun)])
        #expect(try await fixture.records().isEmpty)
    }

    @Test func `a rule a CHECK holds is a refusal, as one of the writer's own is`() async throws {
        let lines = Lines()
        let fixture = try await FlowStoreFixture.make(writeLog: lines.log)
        let flow = try MadeFlow()
        try await fixture.write(flow.opened(fixture.looks))
        // The writer has no rule of its own against a second open row: the index has.
        await #expect(throws: FlowSinkError.refused) { try await fixture.write(flow.opened(fixture.looks)) }
        await #expect(throws: FlowSinkError.refused) { try await fixture.write(MadeFlow(2).updated()) }
        try await fixture.write(MadeFlow(2).opened(fixture.looks))
        #expect(lines.all == [.constraint(ResultCode.SQLITE_CONSTRAINT_UNIQUE.rawValue), .refused(.noOpenRow)])
    }

    @Test func `a full disk is a failed write, and the same batch is written once there is room`() async throws {
        let lines = Lines()
        let fixture = try await FlowStoreFixture.make(writeLog: lines.log)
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
        #expect(lines.all == [.failed(ResultCode.SQLITE_FULL.rawValue), .recovered(1)])
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: """
            CREATE TEMP TRIGGER missing BEFORE INSERT ON flow BEGIN DELETE FROM absent; END
            """)
        }
        await #expect(throws: FlowSinkError.writeFailed) {
            try await fixture.write(MadeFlow(201).opened(fixture.looks))
        }
        #expect(lines.all.last == .failed(ResultCode.SQLITE_ERROR.rawValue))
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
            let expected: FlowSinkError = refusal == .browsersNotNamed ? .browsersNotNamed : .refused
            #expect(FlowStore.sinkError(refusal, "test") == expected)
        }
    }

    // MARK: - Before the browsers are named

    /// The store forgets the list at every quit and could not tell a browser's far end from another's, so it takes
    /// nothing until it has it: not even a run, or a connection with no far end.
    @Test func `a store that was just opened takes nothing until it is told the browsers`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let browser = Made.appKey("/Applications/Browser.app")
        let flow = try MadeFlow(1, Made.app("/Applications/Browser.app", process: Made.process(4242)))
        let before = try await fixture.contents()
        let reopened = FlowStore(database: fixture.flows.database)
        let gap = try #require(ObservationGap(from: Made.time(0), to: Made.time(5), reason: .sourceFailed))
        let batches = try [
            FlowBatch(changes: [flow.opened(fixture.looks)]),
            FlowBatch(changes: [flow.opened(fixture.looks, farEndNotKept: true)]),
            FlowBatch(gaps: [FlowGap(source: .sampling, stream: .connections, gap: gap)]),
        ]
        for batch in batches {
            await #expect(throws: FlowSinkError.browsersNotNamed) { try await reopened.write(batch) }
        }
        await #expect(throws: FlowSinkError.browsersNotNamed) { try await reopened.openRun(FlowStoreFixture.looksRun) }
        #expect(try await fixture.contents() == before)

        try await reopened.scrubFarEnds(of: [browser])
        _ = try await reopened.openRun(FlowStoreFixture.looksRun)
        await #expect(throws: FlowSinkError.refused) { try await reopened.write(batches[0]) }
        try await reopened.write(batches[1])
        try await reopened.write(batches[2])
    }

    @Test func `a failed clearing blocks even a run and an opening with no far end`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let browser = Made.appKey("/Applications/Browser.app")
        let flows = try (1 ... 2).map {
            try MadeFlow(UInt8($0), Made.app("/Applications/Browser.app", process: Made.process(4242)))
        }
        try await fixture.write(flows[0].opened(fixture.looks))
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: """
            CREATE TRIGGER made_up BEFORE UPDATE ON flow BEGIN SELECT RAISE(ABORT, 'made up'); END
            """)
        }
        await #expect(throws: FlowSinkError.self) { try await fixture.store.scrubFarEnds(of: [browser]) }
        #expect(try await fixture.number("SELECT count(*) FROM flow WHERE destination > 1") == 1, "nothing was cleared")
        await #expect(throws: FlowSinkError.browsersNotNamed) { try await fixture.write(flows[1].opened(fixture.looks))
        }
        await #expect(throws: FlowSinkError.browsersNotNamed) {
            try await fixture.write(flows[1].opened(fixture.looks, farEndNotKept: true))
        }
        await #expect(throws: FlowSinkError.browsersNotNamed) {
            try await fixture.store.openRun(FlowStoreFixture.looksRun)
        }

        try await fixture.flows.pool.write { try $0.execute(sql: "DROP TRIGGER made_up") }
        #expect(try await fixture.store.scrubFarEnds(of: [browser]).connections == 1)
        try await fixture.write(flows[1].opened(fixture.looks, farEndNotKept: true))
        #expect(try await fixture.record(flows[0]).facts == flows[0].facts().farEndNotKept())
    }

    // MARK: - Not open, not readable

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
