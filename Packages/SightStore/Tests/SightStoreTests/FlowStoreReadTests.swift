// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// What the store gives back, and how it says what it could not read (store.md §15.7).
struct FlowStoreReadTests {
    private static let day = Made.time(0) ..< Made.time(86400)

    private static func numbers(_ page: FlowPage) -> [UInt8] {
        page.records.map(\.facts.connection.rawValue.uuid.15)
    }

    // MARK: - The cursor

    @Test func `a reader that goes on from each page meets every change once, in order`() async throws {
        let fixture = try await FlowStoreFixture.make()
        for number in 1 ... 5 {
            try await fixture.write(MadeFlow(UInt8(number)).opened(fixture.looks))
        }
        var revision: Int64 = 0
        var pages: [[UInt8]] = []
        var isCut = true
        while isCut {
            let page = try await fixture.store.changes(after: revision, limit: 2)
            pages.append(Self.numbers(page))
            revision = page.revision
            isCut = page.isCut
        }
        #expect(pages == [[1, 2], [3, 4], [5]])
        #expect(revision == 5)

        var again = try MadeFlow(2)
        again.lastSeen = 30
        try await fixture.write(again.updated(), MadeFlow(6).opened(fixture.looks), again.updated())
        let page = try await fixture.store.changes(after: revision, limit: 10)
        #expect(Self.numbers(page) == [6, 2], "a connection changed twice comes once, as it stands now")
        #expect(page.revision == 8)
        let nothing = try await fixture.store.changes(after: 8, limit: 10)
        #expect(nothing.records.isEmpty && !nothing.isCut && nothing.revision == 8)
    }

    @Test func `an empty store's cursor is 0`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let page = try await fixture.store.changes(after: 0, limit: 10)
        #expect(page == FlowPage(records: [], runs: [:], unreadable: 0, revision: 0, isCut: false))
    }

    @Test func `a limit below one reads one, and the largest limit reads all`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.write(MadeFlow(1).opened(fixture.looks), MadeFlow(2).opened(fixture.looks))
        for limit in [0, -5, Int.min] {
            let page = try await fixture.store.changes(after: 0, limit: limit)
            #expect(Self.numbers(page) == [1])
            #expect(page.isCut)
        }
        #expect(try await Self.numbers(fixture.store.changes(after: 0, limit: .max)) == [1, 2])
    }

    // MARK: - Selections

    @Test func `connections are read by actor, by session and by destination, the latest first`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let agent = try Made.agent(process: Made.process(5000))
        try await fixture.write(
            MadeFlow.seen(1, at: 5, to: 7).opened(fixture.looks),
            MadeFlow.seen(2, at: 6, to: 8, agent).opened(fixture.looks),
            MadeFlow.seen(3, at: 7, to: 7, agent).opened(fixture.looks),
            MadeFlow.seen(4, at: 7, to: 8).opened(fixture.looks),
            MadeFlow.seen(5, at: 100_000).opened(fixture.looks)
        )
        let records = try await fixture.records()
        let session = try #require(records[1].sessionID)
        let cases: [(FlowSelection, [UInt8])] = try [
            (.all, [4, 3, 2, 1]),
            (.actor(records[0].actorID), [4, 1]),
            (.actor(records[1].actorID), [3, 2]),
            (.session(session), [3, 2]),
            (.destination(Made.destination(7)), [3, 1]),
            (.destination(Made.destination(8)), [4, 2]),
            (.destination(Made.destination(9)), []),
            (.actor(ActorID()), []),
            (.session(SessionID()), []),
        ]
        for (selection, expected) in cases {
            let page = try await fixture.store.connections(selection, firstSeenIn: Self.day, limit: 10)
            #expect(Self.numbers(page) == expected, "\(selection)")
            #expect(!page.isCut)
            #expect(page.revision == 5)
            guard expected.count > 1 else { continue }
            let cut = try await fixture.store.connections(selection, firstSeenIn: Self.day, limit: 1)
            #expect(Self.numbers(cut) == Array(expected.prefix(1)), "\(selection), cut")
            #expect(cut.isCut)
        }
        let span = Made.time(6) ..< Made.time(7)
        #expect(try await Self.numbers(fixture.store.connections(.all, firstSeenIn: span, limit: 10)) == [2])
    }

    @Test func `the open connections are those with no end`() async throws {
        let fixture = try await FlowStoreFixture.make()
        var ended = try MadeFlow(2)
        ended.end = try FlowEnd(time: Made.time(6), isExact: false, isInsideGap: false)
        try await fixture.write(
            MadeFlow(1).opened(fixture.looks), ended.opened(fixture.looks), MadeFlow.exact(3).opened(fixture.exact)
        )
        #expect(try await Self.numbers(fixture.store.openConnections()) == [1, 3])
    }

    // MARK: - A still open connection's last sighting

    @Test func `a page carries its runs, from which an open connection's last sighting is taken`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow()
        try await fixture.write(flow.opened(fixture.looks))
        try await fixture.store.write(FlowBatch(runs: [FlowRunProgress(
            run: fixture.looks,
            of: FlowStoreFixture.looksRun,
            readThrough: Made.time(60),
            latestLook: Made.time(55),
            ended: nil
        )]))
        let page = try await fixture.store.openConnections()
        #expect(Array(page.runs.keys) == [fixture.looks])
        let record = try #require(page.records.first)
        #expect(record.facts.lastSeen == Made.time(5), "nothing is written for a connection only seen again")
        #expect(page.runs[record.run]?.lastSeen(of: record.facts) == Made.time(55))
    }

    // MARK: - What was observed

    /// The runs and the minutes, counted from the hour, that a span holds.
    private struct Observed {
        let runs: [FlowRunID]
        let minutes: [Int64]
    }

    @Test func `an observation holds the runs, gaps and minutes that reach into the span`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.observe(minutes: 0 ..< 5)
        let ended = try FlowRunProgress(
            run: fixture.exact,
            of: FlowStoreFixture.exactRun,
            readThrough: Made.time(100),
            latestLook: nil,
            ended: Made.time(100)
        )
        try await fixture.store.write(FlowBatch(runs: [ended]))
        let cases: [(Range<Double>, Observed)] = [
            (0 ..< 60, Observed(runs: [fixture.looks, fixture.exact], minutes: [0])),
            (59 ..< 121, Observed(runs: [fixture.looks, fixture.exact], minutes: [0, 1, 2])),
            (150 ..< 900, Observed(runs: [fixture.looks], minutes: [2, 3, 4])),
            (-100 ..< 0, Observed(runs: [], minutes: [])),
        ]
        for (span, expected) in cases {
            let range = Made.time(span.lowerBound) ..< Made.time(span.upperBound)
            let observation = try await fixture.store.observation(over: range)
            #expect(observation.runs.map(\.id) == expected.runs, "\(span)")
            #expect(observation.coverage.map { ($0.minute - Made.minute) / 60 } == expected.minutes, "\(span)")
            #expect(observation.unreadable == 0)
        }
    }

    // MARK: - What cannot be read

    /// The codes `flows-1` leaves room for: a later version may have written them, and this one must not guess.
    /// `FlowStoreUnknownCodeTests` takes each code of the runs, the gaps and the coverage by itself, and
    /// `FlowStoreUnknownFactTests` each of the connections. These two are those that the CHECKs let a connection have.
    @Test func `a connection or a gap with a reserved code is kept, and a minute with one is not`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.write(
            MadeFlow(1).opened(fixture.looks),
            MadeFlow(2).opened(fixture.looks),
            MadeFlow.exact(3).opened(fixture.exact)
        )
        try await fixture.observe(minutes: 0 ..< 3)
        let gap = try #require(ObservationGap(from: Made.time(0), to: Made.time(9), reason: .fellBehind))
        try await fixture.store.write(FlowBatch(gaps: [FlowGap(source: .sampling, stream: .connections, gap: gap)]))
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: "UPDATE flow SET transport = 5 WHERE rev = 1")
            try connection.execute(sql: "UPDATE flow SET host_source = 6 WHERE rev = 3")
            try connection.execute(sql: "UPDATE flow_coverage SET state = 7 WHERE minute = \(Made.minute)")
            try connection.execute(sql: "UPDATE flow_gap SET reason = 12")
        }
        let page = try await fixture.store.changes(after: 0, limit: 10)
        #expect(Self.numbers(page) == [1, 2, 3])
        #expect(page.records.map(\.facts.transport) == [.unknown(.notReported), .known(.tcp), .known(.tcp)])
        #expect(page.records.map(\.facts.hostName) == [
            .unknown(.notCovered), .unknown(.notCovered), .unknown(.notReported),
        ])
        #expect(page.unreadable == 0)
        let observation = try await fixture.store.observation(over: Self.day)
        #expect(observation.coverage.count == 2)
        #expect(observation.gaps.map(\.reason) == [.unknown(.notReported)])
        #expect(observation.unreadable == 1)
        #expect(observation.unrecognized == 1)
    }

    @Test func `a connection that cannot be read is counted, and the cursor passes it`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.write(MadeFlow(1).opened(fixture.looks), MadeFlow(2).opened(fixture.looks))
        try await fixture.damage("UPDATE flow SET sighted = 2 WHERE rev = 2")
        let page = try await fixture.store.changes(after: 0, limit: 10)
        #expect(Self.numbers(page) == [1])
        #expect(page.unreadable == 1)
        #expect(page.revision == 2)
    }

    @Test func `a run that cannot be read is counted, and what it would hold is not said to be whole`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.write(MadeFlow.exact().opened(fixture.exact))
        try await fixture.damage("UPDATE flow_run SET scope = 2 WHERE id = \(fixture.exact.rawValue)")
        #expect(try await fixture.store.observation(over: Self.day).unreadable == 1)
        #expect(try await fixture.store.latestRun(of: .contentFilter) == nil)
        #expect(try await fixture.store.openConnections().runs.isEmpty)
        #expect(try await fixture.refusal(of: MadeFlow.exact().updated()) == "unknownRun")
    }

    // MARK: - What a read costs

    /// Every read of a screen or a cursor seeks, and so does what a revision or a scrub works out at a place: none
    /// walks `flow`, which holds a month of connections, nor `flow_coverage`, which holds a year of minutes. The one
    /// that does is the first part of a day (`FlowStoreDayTests`).
    @Test func `no statement walks a large table whole`() async throws {
        let statements = [
            StoreSQL.flowRecord, StoreSQL.flowsChanged, StoreSQL.flowsFirstSeen, StoreSQL.flowsOfActor,
            StoreSQL.flowsOfSession, StoreSQL.flowsOfDestination, StoreSQL.coverageDuring, StoreSQL.flowOpenRow,
            StoreSQL.contactExists, StoreSQL.contactRecount, StoreSQL.contactDeleteUnbacked,
            StoreSQL.contactForgetLast, StoreSQL.placeReachedBefore, StoreSQL.placeNoLongerFirst,
            StoreSQL.placeFirstForActor, StoreSQL.placeFirstForMac, StoreSQL.scrubCandidates,
            StoreSQL.destinationDeleteUnnamed, StoreSQL.destinationRecount, StoreSQL.flowEndedRow,
            StoreSQL.placeOtherFirst, StoreSQL.longestInterval,
        ]
        let fixture = try await FlowsDatabase.make()
        let scanned = try await fixture.pool.read { connection in
            try statements.map { try FlowsSchemaIndexTests.tablesScanned(by: $0, connection) }
        }
        for (statement, tables) in zip(statements, scanned) {
            #expect(tables.isDisjoint(with: ["flow", "flow_coverage"]), "\(statement): \(tables.sorted())")
        }
    }

    /// The one read that walks an index of `flow` walks the open connections', which holds nothing else. It does so
    /// whatever SQLite knows of the tables' sizes, which the second round has it measure.
    @Test func `the open connections are read from their own index`() async throws {
        let fixture = try await FlowsDatabase.make()
        let plans = try await fixture.pool.write { connection in
            var plans: [[String]] = []
            for _ in 0 ..< 2 {
                for sql in [StoreSQL.flowsOpen, StoreSQL.flowsLeftOpen] {
                    let rows = try Row.fetchAll(connection, sql: "EXPLAIN QUERY PLAN " + sql)
                    plans.append(rows.map { $0["detail"] })
                }
                try connection.execute(sql: "ANALYZE")
            }
            return plans
        }
        #expect(plans.count == 4)
        for details in plans {
            #expect(details.first == "SCAN flow USING INDEX flow_open_connection", "\(details)")
        }
    }

    @Test func `the open connections come in the order they changed, and no ended one with them`() async throws {
        let fixture = try await FlowStoreFixture.make()
        var ended = try MadeFlow(2)
        ended.end = try FlowEnd(time: Made.time(6), isExact: false, isInsideGap: false)
        try await fixture.write(
            MadeFlow(3).opened(fixture.looks), MadeFlow(2).opened(fixture.looks), MadeFlow(1).opened(fixture.looks),
            MadeFlow(3).updated(), ended.updated()
        )
        #expect(try await Self.numbers(fixture.store.openConnections()) == [1, 3])
    }
}
