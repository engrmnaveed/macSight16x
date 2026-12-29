// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// A code this version does not know in the row of a connection, a session, a process or an actor, as a later version
/// or damage leaves one: it costs the one fact that holds it, and nothing more is said than is known. A flag that is
/// neither 0 nor 1 is damage, and costs the row (store.md §15.7).
struct FlowStoreUnknownFactTests {
    // MARK: - Connections

    @Test(arguments: UnknownFact.all)
    func `a connection is kept, and one fact of it is not known`(fact: UnknownFact) async throws {
        let fixture = try await StoredFlow.stored()
        var expected = try await fixture.records()
        #expect(expected.count == StoredFlow.allCases.count)
        let index = Int(fact.flow.rawValue) - 1
        var read = try UnknownFact.Read(expected[index], of: fact.flow)
        #expect(try read.record(as: expected[index]) == expected[index])
        try fact.change(&read)
        expected[index] = try read.record(as: expected[index])

        try await fixture.damage(fact.testDescription)
        let page = try await fixture.store.changes(after: 0, limit: 10)
        #expect(page.records == expected)
        #expect(page.unreadable == 0)
        #expect(try await Self.rowsWithUnknownCodes(in: fixture) == [Int64(fact.flow.rawValue)])
    }

    private static func rowsWithUnknownCodes(in fixture: FlowStoreFixture) async throws -> [Int64] {
        try await fixture.flows.pool.read { connection in
            let statement = try connection.cachedStatement(sql: StoreSQL.flowRecord)
            return try StoredFlow.allCases.map { Int64($0.rawValue) }.filter { id in
                try FlowRow.fetchOne(statement, ["id": id])?.flowRecord().hasUnknownCode == true
            }
        }
    }

    /// The flags of a connection's rows, each where it is not NULL.
    private static let flags: [(flow: StoredFlow, column: String)] = [
        "flow.chain_complete", "flow.root_running", "flow.host_truncated", "flow.first_seen_is_start",
        "flow.end_exact", "flow.end_in_gap", "flow.new_for_actor", "flow.new_for_mac", "process.path_truncated",
        "process.name_truncated", "process.signing_id_truncated", "process.team_id_truncated", "process.platform",
        "process.ad_hoc", "session.root_path_truncated", "session.root_signing_id_truncated",
        "session.root_team_id_truncated", "session.root_platform", "session.root_ad_hoc", "actor.key_truncated",
        "actor.name_truncated",
    ].map { (.agents, $0) } + [(.apps, "flow.sighted")]

    @Test(arguments: flags, [2, -1])
    func `a flag that is neither 0 nor 1 costs its connection, and never reads as yes`(
        flag: (flow: StoredFlow, column: String),
        value: Int
    ) async throws {
        let fixture = try await StoredFlow.stored()
        let before = try await fixture.records()
        let parts = flag.column.split(separator: ".").map(String.init)
        try await fixture.damage(
            "UPDATE \(parts[0]) SET \(parts[1]) = \(value) WHERE \(flag.flow.row(in: parts[0]))"
        )
        let page = try await fixture.store.changes(after: 0, limit: 10)
        #expect(page.records == before.filter { $0.facts.connection.rawValue.uuid.15 != flag.flow.rawValue })
        #expect(page.unreadable == 1)
    }

    /// A column that a later migration adds has to be thought of here.
    @Test func `every code and flag of the four tables is among these`() {
        let known = Set(FlowsSchemaCodeTests.codes.keys).union(FlowsSchemaCodeTests.inUse.keys)
            .union(FlowsSchemaCodeTests.masks.keys)
            .filter { ["flow", "session", "process", "actor"].contains($0.prefix { $0 != "." }) }
        let tried = Set(UnknownFact.all.map(\.column)).union(Self.flags.map(\.column))
            .union(SessionFact.all.map(\.column)).union(SessionFact.flags)
        // No read gives either: a session's kind is its actor's.
        #expect(known.subtracting(tried) == ["session.kind", "process.exit_exact"])
        #expect(tried.isSubset(of: known))
    }

    // MARK: - Roll-ups

    /// What an actor did is counted, whatever its row says of it. Where nothing says who it is, nor is it told where
    /// it connected, since nothing says that it was no browser.
    @Test(arguments: ["kind", "key_kind"])
    func `the minutes and hours of an actor with an unknown code are kept`(column: String) async throws {
        let fixture = try await StoredFlow.stored()
        let span = Made.time(0) ..< Made.time(3600)
        let minutes = try await fixture.store.minutes(in: span)
        let hours = try await fixture.store.hours(in: span)
        let app = try await fixture.records()[1]
        #expect(minutes.actors[app.actorID] == app.attribution.actor)
        try await fixture.damage("UPDATE actor SET \(column) = 99 WHERE \(StoredFlow.apps.row(in: "actor"))")

        let nowMinutes = try await fixture.store.minutes(in: span)
        let nowHours = try await fixture.store.hours(in: span)
        #expect(nowMinutes.unreadable == 0 && nowHours.unreadable == 0)
        let isLost = column == "key_kind"
        let notKnown = FlowActor(of: .notKnown(.notReported), sessionKind: nil)
        for actors in [nowMinutes.actors, nowHours.actors] {
            var expected = minutes.actors
            expected[app.actorID] = isLost ? notKnown : app.attribution.actor
            #expect(actors == expected)
        }
        #expect(Set(nowMinutes.entries) == Set(minutes.entries.map { entry in
            guard isLost, entry.actorID == app.actorID else { return entry }
            return FlowMinute(
                minute: entry.minute, source: entry.source, actorID: entry.actorID, sessionID: nil,
                destination: .known(.notKept), tally: entry.tally
            )
        }))
        #expect(Set(nowHours.entries) == Set(hours.entries.map { entry in
            guard isLost, entry.actorID == app.actorID else { return entry }
            return FlowHour(
                hour: entry.hour, source: entry.source, actorID: entry.actorID, sessionID: nil,
                destinations: .known(.notKept), serviceKey: nil, tally: entry.tally
            )
        }))
    }

    // MARK: - Sessions

    @Test(arguments: SessionFact.all)
    func `a session is kept, and one fact of it is not known`(fact: SessionFact) async throws {
        let fixture = try await SessionFact.stored()
        let before = try await SessionFact.read(fixture)
        try await fixture.damage(fact.testDescription)
        var expected = SessionFact.inner
        fact.change(&expected)
        let now = try await SessionFact.read(fixture)
        #expect(now.sessions.map(\.id) == before.sessions.map(\.id))
        #expect(now.sessions.map(\.actorID) == before.sessions.map(\.actorID))
        #expect(now.sessions.map(\.outerID) == before.sessions.map(\.outerID))
        #expect(try now.sessions.map(\.session) == [expected.session(), SessionFact.outer.session()])
        #expect(now.unreadable == 0)
        #expect(try await fixture.store.session(before.sessions[0].id) == now.sessions[0])
    }

    /// The session it was started inside is not known by anything but its root, so none is known.
    @Test func `an outer session whose rule is not known is not named, and the chain may be incomplete`() async throws {
        let fixture = try await SessionFact.stored()
        try await fixture.damage("UPDATE session SET rule = 9 WHERE agent_key = 'outer-agent'")
        var (inner, outer) = (SessionFact.inner, SessionFact.outer)
        inner.outer = nil
        inner.isChainComplete = false
        outer.program = Made.ruleNotKnown(Made.program(of: outer.root))
        let now = try await SessionFact.read(fixture)
        #expect(try now.sessions.map(\.session) == [inner.session(), outer.session()])
        #expect(now.sessions.map(\.outerID) == [nil, nil])
        #expect(now.unreadable == 0)
    }

    @Test(arguments: SessionFact.flags, [2, -1])
    func `a flag that is neither 0 nor 1 costs its session, and never reads as yes`(
        column: String,
        value: Int
    ) async throws {
        let fixture = try await SessionFact.stored()
        let before = try await SessionFact.read(fixture)
        try await fixture.damage(SessionFact.sql(column, value))
        let now = try await SessionFact.read(fixture)
        #expect(now.sessions.map(\.session.root) == [SessionFact.outer.root])
        #expect(now.unreadable == 1)
        #expect(try await fixture.store.session(before.sessions[0].id) == nil)
    }

    /// The pipeline gives a session back with its end, and the store would then write what only stands for the code, or
    /// a second row where the root is another.
    @Test(arguments: SessionFact.all)
    func `a session with an unknown code is not given to be ended`(fact: SessionFact) async throws {
        let fixture = try await SessionFact.stored(isOver: false)
        #expect(try await fixture.store.leftOpen().sessions.count == 2)
        try await fixture.damage(fact.testDescription)
        #expect(try await fixture.store.leftOpen().sessions.map(\.root) == [SessionFact.outer.root])
    }
}

/// A code no version that runs knows, in one column of what is stored of a session, and what is then read.
struct SessionFact: CustomTestStringConvertible, Sendable {
    let column: String
    let testDescription: String
    let change: @Sendable (inout MadeSession) -> Void

    static let outer = MadeSession(root: Made.root(3000, agent: "outer-agent"), firstSeen: 1)
    static let inner = MadeSession(
        registryName: ObservedString("Example Agent"),
        outer: outer.root,
        project: .known(try! FlowProject(id: ProjectID(), path: ObservedString("/Users/example/example"))),
        hostName: .known(ObservedString("Terminal")),
        firstSeen: 2,
        firstSeenIsStart: true,
        end: (20, 25)
    )

    static func stored(isOver: Bool = true) async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        var inner = inner
        inner.end = isOver ? inner.end : nil
        try await fixture.store.write(FlowBatch(sessions: [outer.session(), inner.session()]))
        return fixture
    }

    static func read(_ fixture: FlowStoreFixture) async throws -> FlowSessionPage {
        try await fixture.store.sessions(during: Made.time(-10) ..< Made.time(100), limit: 10)
    }

    static func sql(_ column: String, _ value: Int, beside: String = "") -> String {
        let parts = column.split(separator: ".").map(String.init)
        let row = parts[0] == "session" ? "agent_key = 'example-agent'" : "key = CAST('example-agent' AS BLOB)"
        return "UPDATE \(parts[0]) SET \(parts[1]) = \(value)\(beside.isEmpty ? "" : ", " + beside) WHERE \(row)"
    }

    private static func of(
        _ column: String,
        beside: String = "",
        _ change: @escaping @Sendable (inout MadeSession) -> Void = { _ in }
    ) -> [SessionFact] {
        [99, -1].map { SessionFact(column: column, testDescription: sql(column, $0, beside: beside), change: change) }
    }

    static let all: [SessionFact] = [
        of("session.rule") { $0.program = Made.ruleNotKnown(Made.program(of: $0.root)) },
        of("session.project_unknown", beside: "project_uuid = NULL, project_path = NULL") {
            $0.project = .unknown(.notReported)
        },
        of("session.host_unknown", beside: "host_name = NULL") { $0.hostName = .unknown(.notReported) },
        of("session.root_validity") { $0.program = .notKnown($0.root) },
        of("session.root_path_unknown", beside: "root_path = NULL") { $0.program = .notKnown($0.root) },
        of("session.root_signing_unknown", beside: UnknownFact.withoutRootSigning) {
            $0.program = .notKnown($0.root)
        },
        of("actor.kind"), of("actor.key_kind"),
    ].flatMap(\.self)

    static let flags = [
        "session.chain_complete", "session.project_path_truncated", "session.project_none", "session.host_none",
        "session.first_seen_is_start", "session.end_exact", "session.root_path_truncated",
        "session.root_signing_id_truncated", "session.root_team_id_truncated", "session.root_platform",
        "session.root_ad_hoc", "actor.key_truncated", "actor.name_truncated",
    ]
}
