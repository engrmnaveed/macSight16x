// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// The session history: made from a session's own facts or from the first connection that names it, and what its later
/// facts change (store.md §15.7).
struct FlowStoreSessionTests {
    private static let project = try! FlowProject(id: ProjectID(), path: ObservedString("/Users/example/example"))
    private static let host = ObservedString("Terminal")

    private func stored(_ fixture: FlowStoreFixture) async throws -> [FlowSessionRecord] {
        try await fixture.store.sessions(during: Made.time(-1000) ..< Made.time(10000), limit: 100).sessions
    }

    private func write(_ sessions: MadeSession..., to fixture: FlowStoreFixture) async throws {
        try await fixture.store.write(FlowBatch(sessions: sessions.map { try $0.session() }))
    }

    @Test func `a session is read back with every fact it was written with`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let outer = MadeSession(root: Made.root(3000, agent: "outer-agent"), firstSeen: 1)
        let inner = MadeSession(
            registryName: ObservedString("Example Agent"),
            outer: outer.root,
            isChainComplete: false,
            project: .known(Self.project),
            hostName: .known(Self.host),
            firstSeen: 2,
            firstSeenIsStart: true,
            end: (20, 25)
        )
        try await write(outer, inner, to: fixture)
        let found = try await stored(fixture)
        #expect(try found.map(\.session) == [inner.session(), outer.session()])
        #expect(found.first?.outerID == found.last?.id)
        #expect(try await fixture.store.session(#require(found.first).id) == found.first)
        #expect(try await fixture.store.session(SessionID()) == nil)
    }

    @Test func `an outer session given after its inner one is written with its own facts`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let outermost = MadeSession(root: Made.root(2000, agent: "c"), project: .known(Self.project), firstSeen: 1)
        let outer = MadeSession(root: Made.root(3000, agent: "b"), outer: outermost.root, firstSeen: 2)
        let inner = MadeSession(root: Made.root(4000, agent: "a"), outer: outer.root, firstSeen: 3)
        try await write(inner, outer, outermost, to: fixture)
        let found = try await stored(fixture)
        #expect(try found.map(\.session) == [inner, outer, outermost].map { try $0.session() })
        #expect(found.map(\.outerID) == [found[1].id, found[2].id, nil])
    }

    @Test func `sessions that each say they are inside the other do not loop`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let roots = [Made.root(3000, agent: "a"), Made.root(4000, agent: "b")]
        try await write(
            MadeSession(root: roots[0], outer: roots[1]),
            MadeSession(root: roots[1], outer: roots[0]),
            to: fixture
        )
        #expect(try await stored(fixture).count == 2)
    }

    @Test func `an outer session the store never heard of is made with nothing known but its agent`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let root = Made.root(3000, agent: "outer-agent")
        try await write(MadeSession(outer: root, firstSeen: 7), to: fixture)
        let found = try await stored(fixture)
        let made = try #require(found.first { $0.session.root == root })
        #expect(made.session.rootProgram == .notKnown(root))
        #expect(made.session.project == .unknown(.notReported))
        #expect(made.session.hostName == .unknown(.notReported))
        #expect(!made.session.isChainComplete)
        #expect(made.session.firstSeen == Made.time(7))

        let known = MadeSession(root: root, project: .known(Self.project), hostName: .absent, firstSeen: 3)
        try await write(known, to: fixture)
        #expect(try await stored(fixture).first { $0.id == made.id }?.session == known.session())
    }

    @Test func `a session is made from the first connection that names it, and learns its facts when they come`(
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow(1, Made.agent(process: Made.process(4242)))
        try await fixture.write(flow.opened(fixture.looks))
        let id = try #require(try await fixture.record(flow).sessionID)
        let made = try #require(try await fixture.store.session(id)).session
        #expect(made.root == Made.root())
        #expect(made.rootProgram == Made.program())
        #expect(made.isChainComplete)
        #expect(made.project == .unknown(.notReported))
        #expect(made.hostName == .unknown(.notReported))
        #expect(made.firstSeen == Made.time(5))
        #expect(!made.firstSeenIsStart)

        let facts = MadeSession(project: .known(Self.project), hostName: .known(Self.host), firstSeen: 1)
        try await write(facts, to: fixture)
        #expect(try await fixture.store.session(id)?.session == facts.session())

        try await fixture.write(MadeFlow(2, Made.agent(process: Made.process(4242))).opened(fixture.looks))
        #expect(try await fixture.records().map(\.sessionID) == [id, id])
        #expect(try await fixture.store.session(id)?.session == facts.session(), "it had all a connection can tell")
    }

    @Test func `a project or a host once known stays, and one the store cleared stays cleared`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await write(MadeSession(project: .known(Self.project), hostName: .known(Self.host)), to: fixture)
        let others: [MadeSession] = try [
            MadeSession(project: .absent, hostName: .absent),
            MadeSession(project: .unknown(.notReported), hostName: .unknown(.notReported)),
            MadeSession(
                project: .known(FlowProject(id: ProjectID(), path: ObservedString("/Users/example/other"))),
                hostName: .known(ObservedString("Another Terminal"))
            ),
        ]
        for other in others {
            try await write(other, to: fixture)
            let session = try #require(try await stored(fixture).first).session
            #expect(session.project == .known(Self.project))
            #expect(session.hostName == .known(Self.host))
        }
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: """
            UPDATE session SET project_uuid = NULL, project_path = NULL, project_unknown = 3,
              host_name = NULL, host_unknown = 3
            """)
        }
        try await write(MadeSession(project: .known(Self.project), hostName: .known(Self.host)), to: fixture)
        let session = try #require(try await stored(fixture).first).session
        #expect(session.project == .unknown(.notKept))
        #expect(session.hostName == .unknown(.notKept))
    }

    @Test func `a project first known by its path is given its identifier, once`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let path = ObservedString("/Users/example/example")
        let unnamed = try FlowProject(id: nil, path: path)
        try await write(MadeSession(project: .known(unnamed)), to: fixture)
        let elsewhere = try FlowProject(id: ProjectID(), path: ObservedString("/Users/example/other"))
        try await write(MadeSession(project: .known(elsewhere)), to: fixture)
        #expect(try await stored(fixture).first?.session.project == .known(unnamed))
        for project in try [Self.project, FlowProject(id: ProjectID(), path: path)] {
            try await write(MadeSession(project: .known(project)), to: fixture)
            #expect(try await stored(fixture).first?.session.project == .known(Self.project))
        }
    }

    @Test func `a first sighting only moves earlier, and the outer session first given stays`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let outer = Made.root(3000, agent: "outer-agent")
        let other = Made.root(2000, agent: "other-agent")
        // Each session written, and what is then stored.
        let steps = [
            (MadeSession(firstSeen: 10), MadeSession(firstSeen: 10)),
            (
                MadeSession(outer: outer, firstSeen: 20, firstSeenIsStart: true),
                MadeSession(outer: outer, firstSeen: 10)
            ),
            (
                MadeSession(outer: other, firstSeen: 5, firstSeenIsStart: true),
                MadeSession(outer: outer, firstSeen: 5, firstSeenIsStart: true)
            ),
            (MadeSession(firstSeen: 5), MadeSession(outer: outer, firstSeen: 5, firstSeenIsStart: true)),
        ]
        for (number, (written, expected)) in steps.enumerated() {
            try await write(written, to: fixture)
            let record = try #require(try await stored(fixture).first { $0.session.root == Made.root() })
            #expect(try record.session == expected.session(), "step \(number)")
        }
    }

    @Test func `the latest word on a session's chain and its end stands, the end held at its first sighting`(
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        let steps: [(MadeSession, end: (Double, Double)?)] = [
            (MadeSession(isChainComplete: false, firstSeen: 10, end: (20, 25)), (20, 25)),
            (MadeSession(isChainComplete: true, firstSeen: 10), nil),
            (MadeSession(isChainComplete: false, firstSeen: 10, end: (2, 4)), (10, 10)),
            (MadeSession(isChainComplete: true, firstSeen: 3, end: (2, 4)), (3, 4)),
        ]
        for (number, step) in steps.enumerated() {
            try await write(step.0, to: fixture)
            let session = try #require(try await stored(fixture).first).session
            #expect(session.isChainComplete == step.0.isChainComplete, "step \(number)")
            #expect(session.end?.lastSeen == step.end.map { Made.time($0.0) }, "step \(number)")
            #expect(session.end?.foundGone == step.end.map { Made.time($0.1) }, "step \(number)")
        }
    }

    @Test func `the sessions of a span are those going on in it, the latest first`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await write(
            MadeSession(root: Made.root(1), firstSeen: 10, end: (20, 30)),
            MadeSession(root: Made.root(2), firstSeen: 40),
            MadeSession(root: Made.root(3), firstSeen: 60, end: (61, 62)),
            to: fixture
        )
        let cases: [(Range<Double>, [Int32])] = [
            (0 ..< 100, [3, 2, 1]), (0 ..< 40, [1]), (30 ..< 40, [1]), (31 ..< 60, [2]), (63 ..< 90, [2]),
        ]
        for (span, expected) in cases {
            let range = Made.time(span.lowerBound) ..< Made.time(span.upperBound)
            let page = try await fixture.store.sessions(during: range, limit: 3)
            #expect(page.sessions.map(\.session.root.process.pid) == expected, "\(span)")
            #expect(!page.isCut && page.unreadable == 0, "\(span)")
        }
        let cut = try await fixture.store.sessions(during: Made.time(0) ..< Made.time(100), limit: 2)
        #expect(cut.sessions.map(\.session.root.process.pid) == [3, 2])
        #expect(cut.isCut)
    }
}
