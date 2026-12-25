// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightCore
@testable import SightFlows
@testable import SightStore
import Testing

/// What is left of a session that turns out to run in another person's login (store.md §15.7): nothing, but what a
/// connection of the person's own that was made in it says.
@Suite(.timeLimit(.minutes(25)))
struct FlowStoreSessionNotKeptTests {
    private static let theirs = Made.root(3000, agent: "their-agent")
    private static let folder = "/Users/example/their-project"
    private static let project = ProjectID()

    /// A session with every fact that says where somebody worked.
    private static func session(_ root: SessionRoot = theirs, firstSeen: Double = 1) throws -> MadeSession {
        try MadeSession(
            root: root,
            project: .known(FlowProject(id: project, path: ObservedString(folder))),
            hostName: .known(ObservedString("Their Terminal")),
            firstSeen: firstSeen,
            firstSeenIsStart: true
        )
    }

    /// A connection of the person's made in a session.
    private static func flow(_ number: UInt8, at second: Double, in root: SessionRoot = theirs) throws -> MadeFlow {
        try .seen(number, at: second, Made.agent(root, process: Made.process(4242)))
    }

    private static func write(
        _ sessions: MadeSession...,
        notKept: SessionRoot...,
        to fixture: FlowStoreFixture
    ) async throws {
        try await fixture.store.write(FlowBatch(sessions: sessions.map { try $0.session() }, sessionsNotKept: notKept))
    }

    private static func stored(_ fixture: FlowStoreFixture) async throws -> [SessionRoot: FlowSessionRecord] {
        let found = try await fixture.store.sessions(during: Made.time(-1000) ..< Made.time(10000), limit: 100)
        return Dictionary(uniqueKeysWithValues: found.sessions.map { ($0.session.root, $0) })
    }

    // MARK: - Nothing names it

    @Test func `one that nothing names leaves no row, and neither does its agent`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let before = try await fixture.contents()
        try await Self.write(Self.session(), to: fixture)
        #expect(try await Self.stored(fixture).count == 1)
        try await Self.write(notKept: Self.theirs, to: fixture)
        #expect(try await fixture.contents() == before)
    }

    @Test func `an agent that another session has stays`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let own = Made.root(4000, agent: "their-agent")
        try await Self.write(Self.session(), Self.session(own), to: fixture)
        try await Self.write(notKept: Self.theirs, to: fixture)
        #expect(try await Self.stored(fixture).keys.map(\.self) == [own])
        #expect(try await fixture.rows("SELECT CAST(key AS TEXT) FROM actor") == [["their-agent"]])
    }

    /// Those inside it are the person's. The one that it was started inside of is too, and stays as it is.
    @Test func `the sessions started inside it name it no more`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let (outer, inner) = (Made.root(2000, agent: "outer-agent"), Made.root(4000, agent: "inner-agent"))
        var (first, middle, last) = try (Self.session(outer), Self.session(), Self.session(inner))
        (middle.outer, last.outer) = (outer, Self.theirs)
        try await Self.write(first, middle, last, to: fixture)
        #expect(try await Self.stored(fixture)[inner]?.session == last.session())
        try await Self.write(notKept: Self.theirs, to: fixture)
        let left = try await Self.stored(fixture)
        (last.outer, last.isChainComplete) = (nil, false)
        #expect(try left.mapValues(\.session) == [outer: first.session(), inner: last.session()])
        #expect(left.values.allSatisfy { $0.outerID == nil })
    }

    /// The feed can tell of a session started inside one, and of the one that it is another login's, between two
    /// commits. The first makes a row of it, and the second takes it back in the same batch.
    @Test func `one that a session of the same batch names leaves nothing`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let inner = Made.root(4000, agent: "inner-agent")
        var made = try Self.session(inner)
        made.outer = Self.theirs
        try await Self.write(made, notKept: Self.theirs, to: fixture)
        (made.outer, made.isChainComplete) = (nil, false)
        #expect(try await Self.stored(fixture).mapValues(\.session) == [inner: made.session()])
        #expect(try await fixture.rows("SELECT CAST(key AS TEXT) FROM actor") == [["inner-agent"]])
    }

    @Test func `one the store has no row of changes nothing`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await Self.write(Self.session(Made.root()), to: fixture)
        let before = try await fixture.contents()
        try await Self.write(notKept: Self.theirs, to: fixture)
        #expect(try await fixture.contents() == before)
        #expect(await fixture.store.compaction == .notOwed)
    }

    // MARK: - A connection names it

    /// The connection is the person's, and says who made it. Whether the session's own facts came before it or after.
    @Test(arguments: [false, true])
    func `one that a connection was made in is as the connection alone makes it`(isFlowFirst: Bool) async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try Self.flow(1, at: 5)
        if isFlowFirst {
            try await fixture.write(flow.opened(fixture.looks))
        }
        try await Self.write(Self.session(), to: fixture)
        if !isFlowFirst {
            try await fixture.write(flow.opened(fixture.looks))
        }
        #expect(try await Self.stored(fixture)[Self.theirs]?.session == Self.session().session())
        try await Self.write(notKept: Self.theirs, to: fixture)

        let plain = try await FlowStoreFixture.make()
        try await plain.write(flow.opened(plain.looks))
        let (left, made) = try await (StoredFlows(fixture.flows.database), StoredFlows(plain.flows.database))
        // When the agent was first seen stays with the agent: other sessions of it may have been seen then. And what
        // the session was started inside is said to be missing.
        #expect(left.differences(from: made, but: ["actor"]) == ["session 0 chain_complete: 0, not 1"])
        #expect(made.count("session") == 1 && made.count("flow") == 1)
        #expect(try await fixture.record(flow).sessionID == Self.stored(fixture)[Self.theirs]?.id)

        // One of the person's after all: it learns its facts as any that a connection made.
        try await Self.write(Self.session(), to: fixture)
        #expect(try await Self.stored(fixture)[Self.theirs]?.session == Self.session().session())
    }

    /// The first of its connections is when it was first seen. An end that it had is gone: a start of Sight may have
    /// written it before the feed told of the session, which may still go on.
    @Test func `the row that stays has the times of its connections, and no end`() async throws {
        let fixture = try await FlowStoreFixture.make()
        var session = try Self.session()
        session.end = (2, 6)
        try await Self.write(session, to: fixture)
        try await fixture.write(
            Self.flow(1, at: 9).opened(fixture.looks), Self.flow(2, at: 5).opened(fixture.looks),
            Self.flow(3, at: 3, in: Made.root()).opened(fixture.looks)
        )
        try await Self.write(notKept: Self.theirs, to: fixture)
        let left = try #require(try await Self.stored(fixture)[Self.theirs]).session
        #expect(left.firstSeen == Made.time(5) && !left.firstSeenIsStart && left.end == nil)
        #expect(try await Self.stored(fixture)[Made.root()]?.session.firstSeen == Made.time(3))

        // A start of Sight gives a bare row an end, and then hears that the session goes on.
        let over = try left.ended(FlowSessionEnd(lastSeen: Made.time(5), foundGone: Made.time(20), isExact: false))
        try await fixture.store.write(FlowBatch(sessions: [over]))
        #expect(try await Self.stored(fixture)[Self.theirs]?.session.end != nil)
        try await Self.write(notKept: Self.theirs, to: fixture)
        #expect(try await Self.stored(fixture)[Self.theirs]?.session == left)
    }

    /// The connections of a month ago have gone, and what they were counted in, or their process, still names it.
    @Test(arguments: ["process", "flow_minute", "flow_hour"])
    func `one that only a count or a process still names stays as bare`(table: String) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await Self.write(Self.session(), to: fixture)
        try await fixture.flows.pool.write { connection in
            let id = try #require(try Int64.fetchOne(connection, sql: "SELECT id FROM session"))
            let actor = try Int64.fetchOne(connection, sql: "SELECT actor FROM session")
            var row = FlowRows.fresh(table, FlowRows.columns(["actor": actor, "session": id]))
            for column in ["destination", "service_key"] where row[column] != nil {
                row[column] = .null
            }
            if table == "flow_hour" {
                row["class"] = 0.databaseValue
            }
            try FlowRows.write(table, row, in: connection)
        }
        try await Self.write(notKept: Self.theirs, to: fixture)
        let left = try #require(try await Self.stored(fixture)[Self.theirs]).session
        #expect(left.project == .unknown(.notReported) && left.hostName == .unknown(.notReported))
        #expect(!left.isChainComplete && !left.firstSeenIsStart && left.firstSeen == Made.time(1))
        #expect(try await fixture.rows("SELECT count(*) FROM \(table)") == [["1"]])
    }

    @Test func `a connection that comes later makes the row again, and one in the same batch does`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await Self.write(Self.session(), to: fixture)
        try await fixture.store.write(FlowBatch(
            sessionsNotKept: [Self.theirs], changes: [Self.flow(1, at: 5).opened(fixture.looks)]
        ))
        let made = try #require(try await Self.stored(fixture)[Self.theirs])
        #expect(made.session.project == .unknown(.notReported) && made.session.firstSeen == Made.time(5))
        #expect(try await fixture.records().map(\.sessionID) == [made.id])
        let before = try await fixture.contents()
        try await Self.write(notKept: Self.theirs, to: fixture)
        #expect(try await fixture.contents() == before, "there is nothing more to take from it")
    }

    // MARK: - The files and the clock

    /// What is deleted may stand in the files' free pages and in the log until they are rebuilt.
    @Test(arguments: [false, true]) func `nothing of it is left in the files`(isNamed: Bool) async throws {
        let fixture = try await FlowStoreFixture.make(clock: HandClock())
        let values = [Self.folder, "Their Terminal"].map { Data($0.utf8) }
        let url = fixture.flows.database.url
        try await Self.write(Self.session(), to: fixture)
        if isNamed {
            try await fixture.write(Self.flow(1, at: 5).opened(fixture.looks))
        }
        #expect(try DatabaseFiles.copies(of: values, at: url) > 0)
        #expect(await fixture.store.compaction == .notOwed)
        try await Self.write(notKept: Self.theirs, to: fixture)
        #expect(await fixture.store.compaction == .owed)
        #expect(await fixture.store.compactIfOwed() == .done)
        #expect(try DatabaseFiles.copies(of: values, at: url) == 0)
    }

    /// Every time of a batch is moved once the clock was put right (`StoreLife`), and the batch is made anew for it.
    @Test func `one is taken back after a correction of the clock too`() async throws {
        let time = try await TimedStore.make(aheadBy: 3600)
        try await time.store.write(FlowBatch(sessions: [Self.session(firstSeen: time.pipelineTime).session()]))
        time.setWall(aheadBy: 0)
        try await time.pass(minutes: 2)
        #expect(try await time.times("first_seen", of: "session") == [[0]], "it was moved by an hour")
        try await time.store.write(FlowBatch(sessionsNotKept: [Self.theirs]))
        #expect(try await time.number("SELECT count(*) FROM session") == 0)
        #expect(try await time.number("SELECT count(*) FROM actor") == 0)
    }
}
