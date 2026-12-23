// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// Reading the roll-ups, and knowing when a minute is complete (store.md §15.10).
struct FlowRollUpReadTests {
    @Test(arguments: [
        (0, [0, 0]), (59.999999, [0, 0]), (60, [60, 0]), (3599.9, [3540, 0]), (3600, [3600, 3600]),
        (1_796_342_399.999_999_8, [1_796_342_340, 1_796_338_800]), (1_796_342_400, [1_796_342_400, 1_796_342_400]),
        (-0.5, [-60, -3600]), (-60, [-60, -3600]), (1e300, [nil, nil]), (-.infinity, [nil, nil]), (.nan, [nil, nil]),
    ] as [(Double, [Int64?])])
    func `a time is in the minute and the hour that began last`(second: Double, starts: [Int64?]) {
        #expect([RollUpTier.minute.start(of: second), RollUpTier.hour.start(of: second)] == starts)
    }

    @Test func `a span takes the minutes that begin in it`() {
        let cases: [(span: Range<Double>, starts: Range<Int64>)] = [
            (0 ..< 60, 0 ..< 60), (0 ..< 61, 0 ..< 120), (1 ..< 60, 60 ..< 60), (0.5 ..< 59, 60 ..< 60),
            (-61 ..< 0, -60 ..< 0),
        ]
        for made in cases {
            let from = Date(timeIntervalSince1970: made.span.lowerBound)
            let to = Date(timeIntervalSince1970: made.span.upperBound)
            #expect(RollUpTier.minute.starts(in: from ..< to) == made.starts, "\(made.span)")
        }
        let always = RollUpTier.hour.starts(in: .distantPast ..< .distantFuture)
        #expect(always.contains(0) && always.contains(1_796_342_400))
    }

    /// Everything there is may be asked for, so no bound of a date may trap.
    @Test func `a span without bounds reads everything`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.write(MadeFlow().opened(fixture.looks))
        let always = Date(timeIntervalSince1970: -.infinity) ..< Date(timeIntervalSince1970: .infinity)
        #expect(try await fixture.store.minutes(in: always).entries.count == 1)
        #expect(try await fixture.store.hours(in: always).entries.count == 1)
    }

    @Test func `an entry says who, in which session, and where`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let attribution = try Made.agent(process: Made.process(4242))
        var flow = try MadeFlow.exact(1, attribution)
        flow.bytes = .known(ByteCounts(sent: 7, received: 9))
        try await fixture.write(flow.opened(fixture.exact))
        let record = try await fixture.record(flow)
        let page = try await fixture.store.minutes(in: Made.time(0) ..< Made.time(60))
        let tally = FlowTally(
            connections: 1,
            exactStarts: 1,
            ended: 0,
            bytes: ByteCounts(sent: 7, received: 9),
            bytesUnknown: 0
        )
        #expect(record.sessionID != nil)
        #expect(try page.entries == [FlowMinute(
            minute: Made.minute,
            source: .contentFilter,
            actorID: record.actorID,
            sessionID: record.sessionID,
            destination: .known(Made.destination(7)),
            tally: tally
        )])
        #expect(page.actors == [record.actorID: attribution.actor])
    }

    /// A later version may write a class this one has no name for. The connections were made all the same.
    @Test(arguments: 5 ... 15)
    func `an hour of a class this version does not know is kept, as not classified`(code: Int) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.write(
            MadeFlow.exact(1).opened(fixture.exact), MadeFlow.exact(2).opened(fixture.exact),
            MadeFlow.seen(3, at: 3600).opened(fixture.looks)
        )
        try await fixture.store.runJobs(at: Made.time(900))
        let span = Made.time(0) ..< Made.time(7200)
        let before = try await fixture.store.hours(in: span)
        #expect(before.entries.map(\.destinations) == [.known(.unrecognized), .known(.unrecognized)])
        #expect(before.unclassified == 0)
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: "UPDATE flow_hour SET class = ? WHERE connections = 2", arguments: [code])
        }
        let after = try await fixture.store.hours(in: span)
        #expect(after.entries.map(\.destinations) == [.unknown(.notReported), .known(.unrecognized)])
        #expect(after.entries.map(\.tally) == before.entries.map(\.tally))
        #expect(after.unclassified == 1 && after.unreadable == 0)
        #expect(after.actors == before.actors)
    }

    /// A damaged row may name nothing.
    @Test func `a row that cannot be read is counted and left out`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.write(
            MadeFlow().opened(fixture.looks), MadeFlow.seen(2, at: 6, to: 8).opened(fixture.looks)
        )
        try await fixture.store.runJobs(at: Made.time(900))
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: "UPDATE destination SET key = x'0320' WHERE id = 3")
        }
        let span = Made.time(0) ..< Made.time(3600)
        let minutes = try await fixture.store.minutes(in: span)
        #expect(minutes.entries.count == 1 && minutes.unreadable == 1)
        try await fixture.flows.pool.write { try $0.execute(sql: "UPDATE actor SET key = x'FF'") }
        let hours = try await fixture.store.hours(in: span)
        #expect(hours.entries.isEmpty && hours.unreadable == 1 && hours.unclassified == 0)
    }

    @Test func `a closed store or a failed read is an error, never an empty page`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let store = fixture.store
        let span = Made.time(0) ..< Made.time(3600)
        let reads: [@Sendable () async throws -> Void] = [
            { _ = try await store.minutes(in: span) }, { _ = try await store.hours(in: span) },
            { _ = try await store.missingConnections(in: span) },
        ]
        try await fixture.flows.pool.write { try $0.execute(sql: "ALTER TABLE flow RENAME TO flow_moved") }
        for read in reads {
            await #expect(throws: FlowReadError.readFailed) { try await read() }
        }
        fixture.flows.database.close()
        for read in reads {
            await #expect(throws: FlowReadError.unavailable) { try await read() }
        }
    }

    /// `flow` holds a month of connections and the roll-ups up to a year. The store has SQLite gather no statistics, so
    /// it plans here as it does for a full store.
    @Test func `no statement of the roll-ups walks a large table whole`() async throws {
        let statements = [
            StoreSQL.rollUpChanged, StoreSQL.rollUpChangedIn, StoreSQL.rollUpTotals, StoreSQL.minutesStored,
            StoreSQL.minuteStore, StoreSQL.minuteDelete, StoreSQL.hoursStored, StoreSQL.hourStore,
            StoreSQL.hourDelete, StoreSQL.hoursShort, StoreSQL.scrubUnrolled,
        ]
        let fixture = try await FlowsDatabase.make()
        let scanned = try await fixture.pool.read { connection in
            try statements.map { try FlowsSchemaIndexTests.tablesScanned(by: $0, connection) }
        }
        for (statement, tables) in zip(statements, scanned) {
            #expect(
                tables.isDisjoint(with: ["flow", "flow_minute", "flow_hour"]),
                "\(statement): \(tables.sorted())"
            )
        }
    }

    @Test func `a time is complete once every run looking then was read past it, or has ended`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let span = Made.time(0) ..< Made.time(3600)
        func isComplete(until second: Double) async throws -> Bool {
            try await fixture.store.observation(over: span).isComplete(until: Made.time(second))
        }
        func read(_ run: FlowRunID, _ made: FlowRun, to second: Double, ended: Double? = nil) async throws {
            try await fixture.store.write(FlowBatch(runs: [FlowRunProgress(
                run: run,
                of: made,
                readThrough: Made.time(second),
                latestLook: nil,
                ended: ended.map(Made.time)
            )]))
        }
        #expect(try await isComplete(until: 0))
        #expect(try await !isComplete(until: 60))
        try await read(fixture.looks, FlowStoreFixture.looksRun, to: 60)
        #expect(try await !isComplete(until: 60), "the other run has yet to be read")
        try await read(fixture.exact, FlowStoreFixture.exactRun, to: 30, ended: 30)
        #expect(try await isComplete(until: 60))
        #expect(try await !isComplete(until: 60.5))
        try await fixture.damage("UPDATE flow_run SET scope = 2 WHERE source = 1")
        #expect(try await !isComplete(until: 60), "a run that cannot be read may have been looking")
    }
}
