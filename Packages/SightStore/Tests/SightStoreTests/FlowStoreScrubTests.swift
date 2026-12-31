// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// The scrub that clears where a browser connected (store.md §15.8).
struct FlowStoreScrubTests {
    @Test func `every trace of where the browser connected is cleared, and its times and counts stay`() async throws {
        let browsed = try await Browsed.make()
        let fixture = browsed.fixture
        let before = try await fixture.records()
        #expect(try await fixture.store.scrubFarEnds(of: [browsed.browser])
            == FlowScrubResult(connections: 3, compaction: .done))

        let after = try await fixture.records()
        #expect(after.map(\.facts.connection) == [1, 2, 4, 3].map { before[$0 - 1].facts.connection })
        #expect(after[3].facts == before[2].facts, "the other app's connection is as it was")
        for (scrubbed, was) in zip(after, [before[0], before[1], before[3]]) {
            #expect(scrubbed.facts == was.facts.farEndNotKept())
            #expect(scrubbed.destination == .known(.notKept))
            #expect(scrubbed.firstContact.forActor == .unknown(.notKept))
            #expect(scrubbed.firstContact.forMac == .unknown(.notKept))
            #expect(scrubbed.attribution == was.attribution)
            #expect(scrubbed.actorID == was.actorID)
        }
        let held = try await fixture.contents().values.joined().joined()
        #expect(!held.contains { $0.contains("example.com") || $0.contains("cb007107") })
        #expect(try await fixture.rows("""
        SELECT actor.name, contact.first_seen, contact.last_seen
        FROM contact JOIN actor ON actor.id = contact.actor
        """) == [["Other", "20.0", "20.0"]])
    }

    @Test func `a destination only the browser named goes, and a shared one keeps only the others' times`(
    ) async throws {
        let browsed = try await Browsed.make()
        let times = "SELECT hex(key), first_seen, last_seen FROM destination WHERE id > 1 ORDER BY key"
        #expect(try await browsed.fixture.rows(times) == [
            ["01CB007107", "5.0", "5.0"], ["01CB007108", "2.0", "90.0"],
        ])
        try await browsed.fixture.store.scrubFarEnds(of: [browsed.browser])
        #expect(try await browsed.fixture.rows(times) == [["01CB007108", "20.0", "20.0"]])
        #expect(try await browsed.fixture.rows("SELECT id, first_seen FROM destination WHERE id = 1") == [["1", "0.0"]])
    }

    @Test func `each connection the scrub changes takes a revision of its own, in the order they had`() async throws {
        let browsed = try await Browsed.make()
        let fixture = browsed.fixture
        let cursor = try await fixture.store.changes(after: 0, limit: 10).revision
        #expect(cursor == 4)
        try await fixture.store.scrubFarEnds(of: [browsed.browser])
        let page = try await fixture.store.changes(after: cursor, limit: 10)
        #expect(try page.records.map(\.facts.connection) == [1, 2, 4, 3].map { try MadeFlow($0).id })
        #expect(page.records.map(\.revision) == [5, 6, 7, 8], "the last is the other app's, now this Mac's first")
        try await fixture.write(MadeFlow(9).opened(fixture.looks))
        #expect(try await fixture.record(MadeFlow(9)).revision == 9)
    }

    @Test func `a second scrub changes nothing, and neither does one of an app never met`() async throws {
        let browsed = try await Browsed.make()
        let unmet = Made.appKey("/Applications/Unmet.app")
        let nothing = FlowScrubResult(connections: 0, compaction: .notOwed)
        let before = try await browsed.fixture.contents()
        #expect(try await browsed.fixture.store.scrubFarEnds(of: [unmet]) == nothing)
        await #expect(throws: FlowSinkError.browsersNotNamed) {
            try await browsed.fixture.store.scrubFarEnds(of: [])
        }
        #expect(try await browsed.fixture.contents() == before)
        try await browsed.fixture.store.scrubFarEnds(of: [browsed.browser])
        let once = try await browsed.fixture.contents()
        #expect(try await browsed.fixture.store.scrubFarEnds(of: [browsed.browser, unmet]) == nothing)
        #expect(try await browsed.fixture.contents() == once)
    }

    /// An app or a program is a browser when it is a listed bundle or lies inside one. No other actor ever is.
    @Test func `every actor inside a listed bundle is scrubbed, and an agent's session and macOS are not`(
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        let bundle = "/Applications/Browser.app"
        let inside = ObservedString(bundle + "/Contents/Helpers/Browser Helper.app")
        let root = SessionRoot(process: Made.processKey(4000), agent: AgentKey(rawValue: bundle), rule: .codeSignature)
        let who = try [
            Made.app(bundle, process: Made.process(5001)),
            Made.attribution(of: .app(bundlePath: inside), process: Made.process(5002)),
            Made.attribution(of: .program(path: inside), process: Made.process(5003)),
            Made.app(bundle + "2", process: Made.process(5004)),
            Made.agent(root, process: Made.process(5005)),
            Made.attribution(of: .system, process: Made.process(5006)),
        ]
        let flows = try who.enumerated().map { try MadeFlow.seen(UInt8($0 + 1), at: 5, to: 7, $1) }
        try await fixture.store.write(FlowBatch(changes: flows.map { try $0.opened(fixture.looks) }))
        #expect(try await fixture.store.scrubFarEnds(of: [Made.appKey(bundle)]).connections == 3)
        let kept = try await fixture.records().filter { !$0.facts.isFarEndNotKept }.map(\.facts.connection)
        #expect(Set(kept) == Set(flows[3...].map(\.id)))
    }

    /// The host name and this Mac's own end tell as much as the far end does.
    @Test func `a connection whose far end was not known loses its host and its local end too`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let browser = try Made.app("/Applications/Browser.app", process: Made.process(4242))
        for number in [UInt8(1), 2] {
            var flow = try MadeFlow.exact(number, browser)
            flow.remote = .unknown(.notReported)
            try await fixture.write(flow.opened(fixture.exact))
        }
        // No provider of today's leaves the far end not covered, the other reason one may be missing for.
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: "UPDATE flow SET remote_unknown = 1, destination_unknown = 1 WHERE id = 2")
        }
        let known = "SELECT remote_unknown FROM flow WHERE host IS NOT NULL AND local_address IS NOT NULL ORDER BY id"
        #expect(try await fixture.rows(known) == [["2"], ["1"]])
        #expect(try await fixture.store.scrubFarEnds(of: [Made.appKey("/Applications/Browser.app")]).connections == 2)
        #expect(try await fixture.rows("""
        SELECT host, host_unknown, local_address, local_port, local_unknown, remote_unknown, destination FROM flow
        """) == Array(repeating: ["NULL", "3", "NULL", "NULL", "3", "3", "1"], count: 2))
    }

    /// Retention deletes a connection 30 days after its end, and may leave its contact.
    @Test func `a place only a contact of the browser's still names goes`() async throws {
        let browsed = try await Browsed.make()
        let fixture = browsed.fixture
        let browser = try await browsed.actor("Browser")
        try await fixture.flows.pool.write { try $0.execute(sql: "DELETE FROM flow WHERE actor = \(browser)") }
        #expect(try await fixture.store.scrubFarEnds(of: [browsed.browser]).connections == 0)
        #expect(try await fixture.rows("SELECT hex(key) FROM destination WHERE id > 1") == [["01CB007108"]])
    }

    // MARK: - After it

    /// Whether its writer knows of the scrub or not, as one that wrote the record before it.
    @Test(arguments: [false, true])
    func `an open connection that was scrubbed goes on with its far end not kept`(isKnown: Bool) async throws {
        let browsed = try await Browsed.make()
        let fixture = browsed.fixture
        try await fixture.store.scrubFarEnds(of: [browsed.browser])
        let browser = try Made.app("/Applications/Browser.app", process: Made.process(4242))
        var open = try MadeFlow.seen(4, at: 90, to: 8, browser)
        open.lastSeen = 100
        try await fixture.write(open.updated(farEndNotKept: isKnown))
        #expect(try await fixture.record(open).facts == open.facts().farEndNotKept())
        #expect(try await fixture.rows("SELECT count(*) FROM contact") == [["1"]])
    }

    /// The store refuses what the pipeline must not send, for as long as the app is on the list it was last given.
    @Test func `a new connection of a listed browser is taken only with its far end not kept`() async throws {
        let browsed = try await Browsed.make()
        let fixture = browsed.fixture
        try await fixture.store.scrubFarEnds(of: [browsed.browser])
        let browser = try Made.app("/Applications/Browser.app", process: Made.process(4242))
        let next = try MadeFlow.seen(5, at: 100, to: 9, browser)
        #expect(try await fixture.refusal(of: next.opened(fixture.looks), browsers: [browsed.browser])
            == "browserFarEnd")
        await #expect(throws: FlowSinkError.refused) { try await fixture.write(next.opened(fixture.looks)) }
        var nameless = next
        nameless.remote = .unknown(.notReported)
        await #expect(throws: FlowSinkError.refused, "a far end not known still leaves this Mac's own") {
            try await fixture.write(nameless.opened(fixture.looks))
        }
        try await fixture.write(next.opened(fixture.looks, farEndNotKept: true))

        let agent = try MadeFlow.seen(6, at: 101, to: 9, Made.agent(process: Made.process(4242)))
        try await fixture.write(agent.opened(fixture.looks))
        #expect(try await fixture.record(agent).destination.isKnown, "an agent's session is no browser")

        try await fixture.store.scrubFarEnds(of: Made.unrelated)
        try await fixture.write(MadeFlow.seen(7, at: 102, to: 9, browser).opened(fixture.looks))
    }
}
