// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// The one revision of a provisional answer (store.md §15.7).
struct FlowStoreRevisionTests {
    /// A connection first given to an app, provisionally, and the answer that replaces it: an agent's session.
    private struct Case {
        let flow: MadeFlow
        let final: FlowAttribution

        init(_ number: UInt8 = 1, at second: Double = 5) throws {
            let bare = try Made.bareProcess(4242)
            flow = try MadeFlow.seen(number, at: second, Made.app(process: bare, joinFlags: .provisional))
            final = try Made.agent(process: Made.process(4242), joinFlags: .revised)
        }
    }

    private static let contacts = """
    SELECT actor.key_kind, contact.first_seen, contact.last_seen FROM contact JOIN actor ON actor.id = contact.actor
    ORDER BY actor.key_kind
    """

    @Test func `a revision replaces who the connection is from, and nothing else but the revision`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        let made = try Case()
        try await fixture.write(made.flow.opened(fixture.looks))
        let before = try await fixture.record(made.flow)
        try await fixture.write(made.flow.revised(made.final))
        let after = try await fixture.record(made.flow)
        #expect(after.attribution == made.final)
        #expect(after.sessionID != nil)
        #expect(after.actorID != before.actorID)
        #expect(after.facts == before.facts)
        #expect(after.destination == before.destination)
        #expect(after.firstContact == before.firstContact)
        #expect(after.revision == 2)
        #expect(try await fixture.rows("""
        SELECT actor.key_kind, process.session IS NOT NULL FROM process JOIN actor ON actor.id = process.actor
        """) == [["0", "1"]], "the process goes with its connection")
    }

    @Test func `an answer that is not provisional, or was already revised, is refused`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let made = try Case()
        let certain = try MadeFlow(2, Made.app(process: Made.process(4242)))
        try await fixture.write(made.flow.opened(fixture.looks), certain.opened(fixture.looks))
        #expect(try await fixture.refusal(of: certain.revised(made.final)) == "notProvisional")
        try await fixture.write(made.flow.revised(made.final))
        #expect(try await fixture.refusal(of: made.flow.revised(made.final)) == "notProvisional")
    }

    @Test func `a revision about another process, or none, is refused`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let made = try Case()
        let unknown = try MadeFlow(2, Made.attribution(
            of: .notKnown(.notReported),
            process: nil,
            joinFlags: .provisional
        ))
        try await fixture.write(
            made.flow.opened(fixture.looks), unknown.opened(fixture.looks),
            MadeFlow(3, Made.app(process: Made.process(5000))).opened(fixture.looks)
        )
        for process in try [Made.process(5000), Made.process(6000), nil] {
            let other = try Made.app(process: process, joinFlags: .revised)
            #expect(try await fixture.refusal(of: made.flow.revised(other)) == "otherProcess")
        }
        #expect(try await fixture.refusal(of: unknown.revised(made.final)) == "otherProcess")
    }

    @Test func `the contact goes to the actor the revision names, and leaves an actor no connection backs`(
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        let made = try Case(1, at: 5)
        var seen = made.flow
        seen.lastSeen = 30
        try await fixture.write(made.flow.opened(fixture.looks), seen.updated())
        #expect(try await fixture.rows(Self.contacts) == [["1", "5.0", "30.0"]])
        try await fixture.write(made.flow.revised(made.final))
        #expect(try await fixture.rows(Self.contacts) == [["0", "5.0", "30.0"]])
    }

    @Test func `an actor another connection still backs keeps the contact that connection shows`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let made = try Case(1, at: 5)
        let backing = try MadeFlow.seen(2, at: 20, Made.app(process: Made.process(5000)))
        try await fixture.write(made.flow.opened(fixture.looks), backing.opened(fixture.looks))
        #expect(try await fixture.rows(Self.contacts) == [["1", "5.0", "20.0"]])
        try await fixture.write(made.flow.revised(made.final))
        #expect(try await fixture.rows(Self.contacts) == [["0", "5.0", "5.0"], ["1", "20.0", "20.0"]])
    }

    /// Retention deletes a connection 30 days after its end and keeps its contact, so a contact older than the revised
    /// connection may have no row left to show it. What the revised connection added to it is not the actor's.
    @Test func `an actor's contact older than the revised connection stays, without its last sighting`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let old = try MadeFlow.seen(9, at: 1, Made.app(process: Made.process(5000)))
        let made = try Case(1, at: 5)
        try await fixture.write(old.opened(fixture.looks), made.flow.opened(fixture.looks))
        try await fixture.flows.pool.write { try $0.execute(sql: "DELETE FROM flow WHERE first_seen < 1796342403") }
        try await fixture.write(made.flow.revised(made.final))
        #expect(try await fixture.rows(Self.contacts) == [["0", "5.0", "5.0"], ["1", "1.0", "1.0"]])
    }

    @Test func `a revision to the same actor keeps its contact, and one of a far end not kept makes none`(
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        let made = try Case()
        let same = try Made.app(process: Made.process(4242), joinFlags: .revised)
        try await fixture.write(made.flow.opened(fixture.looks), made.flow.revised(same))
        #expect(try await fixture.rows(Self.contacts) == [["1", "5.0", "5.0"]])

        let browser = try Case(2)
        try await fixture.write(
            browser.flow.opened(fixture.looks, farEndNotKept: true),
            browser.flow.revised(browser.final)
        )
        #expect(try await fixture.rows(Self.contacts) == [["1", "5.0", "5.0"]])
        #expect(try await fixture.record(browser.flow).firstContact.forActor == .unknown(.notKept))
    }
}
