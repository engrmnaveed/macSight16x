// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightActorsCore
import SightCore
import SightFlows
@testable import SightStore
import Testing

/// How long the store keeps where the program of a session is (store.md §15.11): until nothing it has by the minute or
/// one by one can say where the session connected, for only until then is there anything to clear by it.
struct FlowRetentionSessionPathTests {
    private static let day = FlowStoreFixture.day
    private static let told = ToldLife.session

    private static let programs = """
    SELECT root_pid, root_path, root_path_truncated, root_path_unknown, root_signing_id, root_signing_unknown
    FROM session ORDER BY root_pid
    """

    private static func session(
        _ pid: Int32,
        endedAt end: Double?,
        path: FlowFact<ObservedString> = .known(ObservedString(Made.rootPath)),
        signing: FlowFact<SigningIdentity> = .known(Made.rootSigning)
    ) throws -> FlowSession {
        let root = Made.root(pid)
        return try MadeSession(
            root: root,
            program: Made.program(of: root, path: path, signing: signing),
            end: end.map { ($0 - 1, $0) }
        ).session()
    }

    /// A session of an agent the person added, which ended at second 99, and what one of its processes did.
    private static func ended(with flows: [MadeFlow], notKept: Bool = false) async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        let session = try MadeSession(root: told, program: Made.program(of: told), end: (98, 99)).session()
        try await fixture.store.write(FlowBatch(
            sessions: [session], changes: flows.map { try $0.opened(fixture.looks, farEndNotKept: notKept) }
        ))
        return fixture
    }

    private static func flow(_ number: UInt8, at second: Double, end: Double?) throws -> MadeFlow {
        let agent = try Made.agent(told, process: Made.process(4242))
        let flow = try MadeFlow.seen(number, at: second, to: number, agent)
        return try end.map { try flow.ended(at: $0) } ?? flow
    }

    private static func path(in fixture: FlowStoreFixture) async throws -> FlowFact<ObservedString>? {
        try await fixture.store.leftOpenOrEnded().first?.rootProgram.path
    }

    @Test func `it goes thirty-one days after the session's end, and nothing else of the program does`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let long = ObservedString(String(repeating: "/abcd", count: 1000))
        try await fixture.store.write(FlowBatch(sessions: [
            Self.session(4001, endedAt: 99), Self.session(4002, endedAt: 99, path: .known(long)),
            Self.session(4003, endedAt: 99, signing: .unknown(.notCovered)),
            Self.session(4004, endedAt: 99, path: .unknown(.notReported)),
            Self.session(4005, endedAt: 99, path: .unknown(.notCovered)),
            Self.session(4006, endedAt: 100), Self.session(4007, endedAt: nil),
        ]))
        let before = try await fixture.rows(Self.programs)
        #expect(before[1][2] == "1", "the long one was cut")

        try await fixture.measureAges(from: 31 * Self.day + 99)
        #expect(try await fixture.retention { try $0.expire(.sessionPaths) })
        #expect(try await fixture.rows(Self.programs) == before, "a moment before")

        try await fixture.measureAges(from: 31 * Self.day + 100)
        #expect(try await fixture.retention { try $0.expire(.sessionPaths) })
        let gone = ["NULL", "0", "3"]
        #expect(try await fixture.rows(Self.programs) == [
            ["4001"] + gone + ["com.example.agent", "NULL"], ["4002"] + gone + ["com.example.agent", "NULL"],
            ["4003"] + gone + ["NULL", "1"],
        ] + before[3...])
    }

    /// What one of the session's processes did, and whether that still says where after the day's work.
    struct Trace: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let first: Double
        let end: Double?
        let notKept: Bool
        let waits: Bool
        /// What is left of it when the path is looked at: connections and minutes.
        let left: [String]
    }

    /// At a reference of thirty-one days and a hundred seconds a connection is kept that ended after a day and a
    /// hundred seconds, and every minute from the second one on.
    static let traces = [
        Trace(testDescription: "one that is open", first: 50, end: nil, notKept: false, waits: true, left: ["1", "0"]),
        Trace(
            testDescription: "one that is open, stored without its far end",
            first: 50, end: nil, notKept: true, waits: false, left: ["1", "0"]
        ),
        Trace(
            testDescription: "one that ended a month ago", first: 50, end: day + 200, notKept: false, waits: true,
            left: ["1", "0"]
        ),
        Trace(
            testDescription: "a minute that names the place", first: day, end: day + 50, notKept: false, waits: true,
            left: ["0", "1"]
        ),
        Trace(
            testDescription: "a minute with no place to name", first: day, end: day + 50, notKept: true, waits: false,
            left: ["0", "1"]
        ),
        Trace(
            testDescription: "nothing any more", first: 50, end: 60, notKept: false, waits: false, left: ["0", "0"]
        ),
    ]

    /// A process may go on after its session ended, and a connection may outlive both.
    @Test(arguments: traces)
    func `it waits for the last that says where the session connected`(trace: Trace) async throws {
        let fixture = try await Self.ended(
            with: [Self.flow(1, at: trace.first, end: trace.end)], notKept: trace.notKept
        )
        try await fixture.rollOnly()
        try await fixture.measureAges(from: 31 * Self.day + 100)
        for kind in [FlowRetention.Expiring.connections, .minutes, .sessionPaths] {
            try await fixture.retention { while try !$0.expire(kind) {} }
        }
        #expect(try await fixture.rows("""
        SELECT (SELECT count(*) FROM flow), (SELECT count(*) FROM flow_minute)
        """) == [trace.left])
        let expected: FlowFact<ObservedString> = trace.waits
            ? .known(ObservedString(Made.rootPath)) : .unknown(.notKept)
        #expect(try await Self.path(in: fixture) == expected)
        #expect(try await fixture.number("SELECT count(*) FROM session WHERE root_signing_id IS NOT NULL") == 1)
    }

    /// Another session's connections do not hold it.
    @Test func `each session waits for its own alone`() async throws {
        let fixture = try await Self.ended(with: [])
        let other = Made.root(5000)
        let agent = try Made.agent(other, process: Made.process(5001))
        try await fixture.open([MadeFlow.seen(1, at: 50, to: 1, agent), MadeFlow.seen(2, at: 50, to: 2)])
        try await fixture.runDay(at: 31 * Self.day + 100)
        #expect(try await fixture.rows("SELECT root_pid, root_path FROM session ORDER BY root_pid") == [
            ["4000", "NULL"], ["5000", Made.rootPath],
        ])
    }

    /// The day's own work does it, the connections and the minutes before it. What the store then says of the session
    /// is that it no longer has the path: for an agent the person added that settles nothing any more.
    @Test func `the day's work lets go of it, and nobody teaches it again`() async throws {
        let fixture = try await Self.ended(with: [Self.flow(1, at: 50, end: 60)])
        try await fixture.store.scrubFarEnds(of: PipelineProgram.browsers)
        try await fixture.runDay(at: 30 * Self.day + 100)
        #expect(try await Self.path(in: fixture) == .known(ObservedString(Made.rootPath)))
        try await fixture.runDay(at: 31 * Self.day + 100)
        #expect(try await Self.path(in: fixture) == .unknown(.notKept))
        #expect(try await fixture.number("SELECT count(*) FROM flow_hour WHERE session IS NOT NULL") == 1)

        let program = try #require(try await fixture.store.leftOpenOrEnded().first?.rootProgram)
        #expect(program == Made.program(of: Self.told, path: .unknown(.notKept)))
        #expect(PipelineProgram.browsers.standing(of: program) == .pathGoneByAge)
        let late = try Self.flow(2, at: 31 * Self.day + 200, end: nil)
        try await fixture.write(late.opened(fixture.looks))
        #expect(try await Self.path(in: fixture) == .unknown(.notKept))
        #expect(try await fixture.record(late).facts.isFarEndNotKept, "the row cannot vouch for the program")
        #expect(fixture.store.farEndsLeftOut == 1)
    }

    /// A year of sessions of agents the person added, twenty a day, each long over: the first day's work lets go of
    /// their paths, and from then on they cost nothing but the look.
    @Test func `a year of sessions whose paths went is not written again`() async throws {
        let fixture = try await Self.ended(with: [])
        let count = 365 * 20
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: """
            WITH RECURSIVE number (value) AS (VALUES (1) UNION ALL SELECT value + 1 FROM number WHERE value < \(count))
            INSERT INTO session (uuid, actor, root_pid, root_start, agent_key, rule, kind, chain_complete, project_none,
              host_none, first_seen, first_seen_is_start, end_last_seen, end_found_gone, end_exact,
              root_path, root_path_unknown, root_signing_id, root_team_id, root_platform, root_ad_hoc, root_validity,
              root_signing_unknown)
            SELECT randomblob(16), actor, value + 10000, root_start, agent_key, rule, kind, chain_complete, 1, 1,
              first_seen + value * 4320, 0, first_seen + value * 4320 + 60, first_seen + value * 4320 + 61, 0,
              root_path, NULL, root_signing_id, root_team_id, root_platform, root_ad_hoc, root_validity, NULL
            FROM session, number
            """)
        }
        var written: [Int] = []
        for day in [400, 401] {
            try await fixture.measureAges(from: Double(day) * Self.day)
            try await written.append(fixture.flows.pool.write { connection in
                let before = connection.totalChangesCount
                let retention = try FlowRetention(connection, classifier: MadeServices.classifier)
                _ = try retention.expire(.sessionPaths)
                return connection.totalChangesCount - before
            })
        }
        #expect(written == [count + 1, 0])
    }
}

private extension FlowStore {
    /// Every session of the fixture's days, whether it ended or not.
    func leftOpenOrEnded() async throws -> [FlowSession] {
        let days = Made.time(-86400) ..< Made.time(40 * 86400)
        return try await sessions(during: days, limit: 100).sessions.map(\.session)
    }
}
