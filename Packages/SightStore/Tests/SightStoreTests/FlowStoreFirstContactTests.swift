// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightCore
import SightFlows
@testable import SightStore
import Testing

/// Whose first contact a stored connection tells of, once a revision named its final actor or a browser's connections
/// were cleared (store.md §15.7 and §15.8).
struct FlowStoreFirstContactTests {
    /// A connection's answers, for its actor and for this Mac.
    private static func answers(_ flow: MadeFlow, _ fixture: FlowStoreFixture) async throws -> [Bool?] {
        let first = try await fixture.record(flow).firstContact
        return [first.forActor.value, first.forMac.value]
    }

    /// A connection given to a program at first, and later to the agent's session the program is.
    private struct Agent {
        let flow: MadeFlow
        let final: FlowAttribution

        init(_ number: UInt8, at second: Double, session: Int32 = 1, as path: String = "/opt/agent/bin/agent") throws {
            let process = try Made.process(4000 + session)
            flow = try MadeFlow.seen(number, at: second, Made.attribution(
                of: .program(path: ObservedString(path)),
                process: process,
                joinFlags: .provisional
            ))
            final = try Made.agent(Made.root(4000 + session), process: process, joinFlags: .revised)
        }

        func open(_ fixture: FlowStoreFixture) throws -> FlowChange {
            try flow.opened(fixture.looks)
        }

        func revise() throws -> FlowChange {
            try flow.revised(final)
        }
    }

    private static func aged() async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        return fixture
    }

    // MARK: - After a revision

    @Test func `an agent is new at a place in its first session there, and in no later one`() async throws {
        let fixture = try await Self.aged()
        for session in 1 ... 3 {
            let agent = try Agent(UInt8(session), at: Double(session) * 100, session: Int32(session))
            try await fixture.write(agent.open(fixture))
            try await fixture.write(agent.revise())
            let isFirst = session == 1
            #expect(try await Self.answers(agent.flow, fixture) == [isFirst, isFirst], "session \(session)")
        }
    }

    @Test func `an agent is new at a place the first actor knew and the agent never reached`() async throws {
        let fixture = try await Self.aged()
        let terminal = "/opt/example/bin/terminal"
        let known = try MadeFlow.seen(9, at: 1, Made.attribution(
            of: .program(path: ObservedString(terminal)),
            process: Made.process(900)
        ))
        let agent = try Agent(1, at: 5, as: terminal)
        try await fixture.write(known.opened(fixture.looks), agent.open(fixture))
        #expect(try await Self.answers(agent.flow, fixture) == [false, false], "the terminal had been there")
        try await fixture.write(agent.revise())
        #expect(try await Self.answers(agent.flow, fixture) == [true, false])
        #expect(try await Self.answers(known, fixture) == [true, true], "the terminal's own answer stays")

        let next = try MadeFlow.seen(2, at: 6, Made.agent(Made.root(4001), process: Made.process(4001)))
        try await fixture.write(next.opened(fixture.looks))
        #expect(try await Self.answers(next, fixture) == [false, false])
    }

    /// The agent's own connection, known to be its at once, comes between the two writes of an earlier one.
    @Test func `of two connections of an agent only the first written is its first contact`() async throws {
        for isKnownFirst in [false, true] {
            let fixture = try await Self.aged()
            let agent = try Agent(1, at: 5)
            let own = try MadeFlow.seen(2, at: 5, Made.agent(Made.root(4001), process: Made.process(4001)))
            let openings = try [agent.open(fixture), own.opened(fixture.looks)]
            try await fixture.store.write(FlowBatch(changes: isKnownFirst ? openings.reversed() : openings))
            let before = try await fixture.record(own).revision
            try await fixture.write(agent.revise())
            let first = isKnownFirst ? own : agent.flow
            let second = isKnownFirst ? agent.flow : own
            #expect(try await Self.answers(first, fixture) == [true, true])
            #expect(try await Self.answers(second, fixture) == [false, false])
            let took = try await fixture.record(own).revision > before
            #expect(took == !isKnownFirst, "a connection whose answer changed takes a revision, so a reader meets it")
        }
    }

    /// Connections count in the order they were written, and one held longer may have been first seen earlier.
    @Test func `an agent's connection seen earlier but written later is not its first contact as well`() async throws {
        let fixture = try await Self.aged()
        let agent = try Agent(1, at: 5)
        let own = try MadeFlow.seen(2, at: 3, Made.agent(Made.root(4001), process: Made.process(4001)))
        try await fixture.write(agent.open(fixture), own.opened(fixture.looks))
        #expect(try await Self.answers(own, fixture) == [true, false], "nothing of the agent's was stored yet")
        let before = try await fixture.record(own).revision
        try await fixture.write(agent.revise())
        #expect(try await Self.answers(agent.flow, fixture) == [true, true])
        #expect(try await Self.answers(own, fixture) == [false, false])
        #expect(try await fixture.record(own).revision > before, "so a reader meets it")
    }

    @Test func `the first actor's next connection is its first contact once the earlier one was the agent's`(
    ) async throws {
        let fixture = try await Self.aged()
        let agent = try Agent(1, at: 5)
        let program = try MadeFlow.seen(2, at: 6, Made.attribution(
            of: .program(path: ObservedString("/opt/agent/bin/agent")),
            process: Made.process(900)
        ))
        try await fixture.write(agent.open(fixture), program.opened(fixture.looks))
        #expect(try await Self.answers(program, fixture) == [false, false])
        try await fixture.write(agent.revise())
        #expect(try await Self.answers(program, fixture) == [true, false])
        #expect(try await Self.answers(agent.flow, fixture) == [true, true])
    }

    @Test func `two connections of an agent give the same answers whichever is revised first`() async throws {
        for order in [[0, 1], [1, 0]] {
            let fixture = try await Self.aged()
            let agents = try [Agent(1, at: 5), Agent(2, at: 6)]
            try await fixture.store.write(FlowBatch(changes: agents.map { try $0.open(fixture) }))
            for index in order {
                try await fixture.write(agents[index].revise())
            }
            #expect(try await Self.answers(agents[0].flow, fixture) == [true, true], "\(order)")
            #expect(try await Self.answers(agents[1].flow, fixture) == [false, false], "\(order)")
        }
    }

    @Test func `an answer that was not known stays so after a revision, and the next one counts the connection`(
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        let agent = try Agent(1, at: 5)
        try await fixture.write(agent.open(fixture))
        try await fixture.ageContactHistory()
        let own = try MadeFlow.seen(2, at: 6, Made.agent(Made.root(4001), process: Made.process(4001)))
        try await fixture.write(own.opened(fixture.looks))
        #expect(try await Self.answers(own, fixture) == [true, false], "nothing of the agent's was stored yet")
        try await fixture.write(agent.revise())
        #expect(try await fixture.record(agent.flow).firstContact.forActor == .unknown(.notReported))
        #expect(try await Self.answers(own, fixture) == [false, false])
    }

    // MARK: - After a scrub

    private static let browser = Made.appKey("/Applications/Browser.app")

    private static func app(_ name: String, _ number: UInt8, at second: Double) throws -> MadeFlow {
        let attribution = try Made.app("/Applications/\(name).app", process: Made.process(5000 + Int32(number)))
        return try MadeFlow.seen(number, at: second, attribution)
    }

    @Test func `after a scrub the first of the others is this Mac's first contact`() async throws {
        let fixture = try await Self.aged()
        let flows = try [
            Self.app("Browser", 1, at: 1), Self.app("Mail", 2, at: 2), Self.app("Notes", 3, at: 3),
            Self.app("Mail", 4, at: 4),
        ]
        try await fixture.store.write(FlowBatch(changes: flows.map { try $0.opened(fixture.looks) }))
        try await fixture.store.scrubFarEnds(of: [Self.browser])
        #expect(try await Self.answers(flows[1], fixture) == [true, true])
        #expect(try await Self.answers(flows[2], fixture) == [true, false])
        #expect(try await Self.answers(flows[3], fixture) == [false, false])
        let revisions = try await [fixture.record(flows[2]).revision, fixture.record(flows[3]).revision]
        #expect(revisions == [3, 4], "a connection whose answer stays takes no revision")
    }

    /// The browser came first. An agent's connection after it was given to the agent only later, so another of the
    /// agent's, seen earlier but written last, was the agent's first. With the browser's gone, the one written first is
    /// this Mac's first contact and the agent's, and it alone.
    @Test(arguments: [false, true])
    func `an agent has one first contact once the browser before it is cleared`(isRevision: Bool) async throws {
        let fixture = try await Self.aged()
        let process = try Made.process(5001)
        let renamed = try Made.attribution(
            of: .program(path: ObservedString("/opt/copy/bin/renamed")),
            process: process,
            joinFlags: .provisional
        )
        let listed = try Made.app("/Applications/Browser.app", process: process)
        let first = try MadeFlow.seen(1, at: 1, isRevision ? renamed : listed)
        let agent = try Agent(2, at: 5)
        let own = try MadeFlow.seen(3, at: 3, Made.agent(Made.root(4001), process: Made.process(4001)))
        try await fixture.write(first.opened(fixture.looks), agent.open(fixture), own.opened(fixture.looks))
        try await fixture.write(agent.revise())
        #expect(try await Self.answers(agent.flow, fixture) == [false, false])
        #expect(try await Self.answers(own, fixture) == [true, false], "it was seen earlier")
        let before = try await fixture.record(own).revision
        if isRevision {
            let browsers = try Made.app("/Applications/Browser.app", process: process, joinFlags: .revised)
            try await fixture.write(first.revised(browsers, keepsFarEnd: false))
        } else {
            try await fixture.store.scrubFarEnds(of: [Self.browser])
        }
        #expect(try await Self.answers(agent.flow, fixture) == [true, true])
        #expect(try await Self.answers(own, fixture) == [false, false])
        #expect(try await fixture.record(own).revision > before, "so a reader meets it")
    }

    /// The rows of an app that was there before the browser may be gone when the scrub comes.
    @Test func `another app that reached a place before the browser keeps the others' answers`() async throws {
        for isContactLeft in [true, false] {
            let fixture = try await Self.aged()
            let flows = try [
                Self.app("Mail", 1, at: 1), Self.app("Browser", 2, at: 2), Self.app("Notes", 3, at: 3),
            ]
            try await fixture.store.write(FlowBatch(changes: flows.map { try $0.opened(fixture.looks) }))
            try await fixture.flows.pool.write { connection in
                try connection.execute(sql: "DELETE FROM flow WHERE id = 1")
                if !isContactLeft {
                    try connection.execute(sql: "DELETE FROM contact WHERE actor = 1")
                }
            }
            try await fixture.store.scrubFarEnds(of: [Self.browser])
            #expect(try await Self.answers(flows[2], fixture) == [true, false], "contact left: \(isContactLeft)")
        }
    }

    /// With the browser's own rows gone too, only the contacts that remain can say who came first.
    @Test func `once the browser's connections are gone the contacts left decide`() async throws {
        for isMailThere in [true, false] {
            let fixture = try await Self.aged()
            let flows = try [
                Self.app("Browser", 1, at: 1), Self.app("Mail", 2, at: 2), Self.app("Notes", 3, at: 3),
            ]
            try await fixture.store.write(FlowBatch(changes: flows.map { try $0.opened(fixture.looks) }))
            try await fixture.flows.pool.write { connection in
                try connection.execute(sql: "DELETE FROM flow WHERE id < 3")
                if !isMailThere {
                    try connection.execute(sql: "DELETE FROM contact WHERE actor = 2")
                }
            }
            try await fixture.store.scrubFarEnds(of: [Self.browser])
            #expect(try await Self.answers(flows[2], fixture) == [true, !isMailThere], "Mail's contact: \(isMailThere)")
        }
    }

    @Test func `a scrub never makes an answer of one that was not known`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let early = try [Self.app("Browser", 1, at: 1), Self.app("Mail", 2, at: 2)]
        try await fixture.store.write(FlowBatch(changes: early.map { try $0.opened(fixture.looks) }))
        try await fixture.ageContactHistory()
        let late = try Self.app("Notes", 3, at: 3)
        try await fixture.write(late.opened(fixture.looks))
        try await fixture.store.scrubFarEnds(of: [Self.browser])
        #expect(try await fixture.record(early[1]).firstContact.forMac == .unknown(.notReported))
        #expect(try await Self.answers(late, fixture) == [true, false], "Mail had been there")
    }

    @Test func `two browsers scrubbed at once leave nothing of either`() async throws {
        for order in [["Browser", "Second"], ["Second", "Browser"]] {
            let fixture = try await Self.aged()
            let flows = try [
                Self.app(order[0], 1, at: 1), Self.app(order[1], 2, at: 2), Self.app("Mail", 3, at: 3),
            ]
            try await fixture.store.write(FlowBatch(changes: flows.map { try $0.opened(fixture.looks) }))
            let second = Made.appKey("/Applications/Second.app")
            #expect(try await fixture.store.scrubFarEnds(of: [Self.browser, second]).connections == 2)
            #expect(try await Self.answers(flows[2], fixture) == [true, true])
        }
    }
}
