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
    /// A browser that connected to 203.0.113.7 alone and to 203.0.113.8, and another app that connected to 203.0.113.8.
    private struct Browsed {
        let fixture: FlowStoreFixture
        let browser = Made.appKey("/Applications/Browser.app")

        static func make() async throws -> Browsed {
            let browsed = try await Browsed(fixture: FlowStoreFixture.make())
            try await browsed.fixture.ageContactHistory()
            let browser = try Made.app("/Applications/Browser.app", process: Made.process(4242))
            let other = try Made.app("/Applications/Other.app", process: Made.process(5000))
            var alone = try MadeFlow.exact(1, browser)
            alone.end = try FlowEnd(time: Made.time(6), isExact: true, isInsideGap: false)
            try await browsed.fixture.write(
                alone.opened(browsed.fixture.exact),
                MadeFlow.seen(2, at: 2, to: 8, browser).opened(browsed.fixture.looks),
                MadeFlow.seen(3, at: 20, to: 8, other).opened(browsed.fixture.looks),
                MadeFlow.seen(4, at: 90, to: 8, browser).opened(browsed.fixture.looks)
            )
            return browsed
        }

        /// The id the store gave an actor's row.
        func actor(_ name: String) async throws -> String {
            try #require(try await fixture.rows("SELECT id FROM actor WHERE name = '\(name)'").first?.first)
        }
    }

    @Test func `every trace of where the browser connected is cleared, and its times and counts stay`() async throws {
        let browsed = try await Browsed.make()
        let fixture = browsed.fixture
        let before = try await fixture.records()
        #expect(try await fixture.store.scrubFarEnds(of: browsed.browser) == 3)

        let after = try await fixture.records()
        #expect(after.map(\.facts.connection) == [3, 1, 2, 4].map { before[$0 - 1].facts.connection })
        #expect(after[0] == before[2], "the other app's connection is as it was")
        for (scrubbed, was) in zip(after.dropFirst(), [before[0], before[1], before[3]]) {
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
        try await browsed.fixture.store.scrubFarEnds(of: browsed.browser)
        #expect(try await browsed.fixture.rows(times) == [["01CB007108", "20.0", "20.0"]])
        #expect(try await browsed.fixture.rows("SELECT id, first_seen FROM destination WHERE id = 1") == [["1", "0.0"]])
    }

    @Test func `each scrubbed connection takes a revision of its own, in the order they had`() async throws {
        let browsed = try await Browsed.make()
        let fixture = browsed.fixture
        let cursor = try await fixture.store.changes(after: 0, limit: 10).revision
        #expect(cursor == 4)
        try await fixture.store.scrubFarEnds(of: browsed.browser)
        let page = try await fixture.store.changes(after: cursor, limit: 10)
        #expect(page.records.map(\.revision) == [5, 6, 7])
        #expect(page.revision == 7)
        try await fixture.write(MadeFlow(9).opened(fixture.looks))
        #expect(try await fixture.record(MadeFlow(9)).revision == 8)
    }

    @Test func `a second scrub changes nothing, and neither does one of an app never met`() async throws {
        let browsed = try await Browsed.make()
        let unmet = Made.appKey("/Applications/Unmet.app")
        #expect(try await browsed.fixture.store.scrubFarEnds(of: unmet) == 0)
        try await browsed.fixture.store.scrubFarEnds(of: browsed.browser)
        let once = try await browsed.fixture.contents()
        #expect(try await browsed.fixture.store.scrubFarEnds(of: browsed.browser) == 0)
        #expect(try await browsed.fixture.contents() == once)
    }

    @Test func `an agent's session, macOS and an actor not known are not browsers`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let actors: [AttributedActor] = [.session(Made.root()), .system, .notKnown(.notReported)]
        for actor in actors {
            await #expect(throws: FlowSinkError.refused) {
                try await fixture.store.scrubFarEnds(of: ActorKey(of: actor))
            }
        }
        let program = ActorKey(of: .program(path: ObservedString("/opt/example/bin/browser")))
        #expect(try await fixture.store.scrubFarEnds(of: program) == 0)
    }

    @Test func `an open connection that was scrubbed goes on only with its far end not kept`() async throws {
        let browsed = try await Browsed.make()
        let fixture = browsed.fixture
        try await fixture.store.scrubFarEnds(of: browsed.browser)
        let browser = try Made.app("/Applications/Browser.app", process: Made.process(4242))
        var open = try MadeFlow.seen(4, at: 90, to: 8, browser)
        open.lastSeen = 100
        #expect(try await fixture.refusal(of: open.updated()) == "farEndWouldChange")
        try await fixture.write(open.updated(farEndNotKept: true))
        #expect(try await fixture.record(open).facts == open.facts().farEndNotKept())
        #expect(try await fixture.rows("SELECT count(*) FROM contact") == [["1"]])
    }

    // MARK: - Roll-ups

    /// Writes roll-up rows of a table straight into it: the job that makes them comes later.
    private func insert(_ rows: [Columns], into table: String, _ fixture: FlowStoreFixture) async throws {
        try await fixture.flows.pool.write { connection in
            for row in rows {
                try FlowRows.write(table, row, in: connection)
            }
        }
    }

    @Test func `the browser's minutes are folded into the destination not kept, and keep what they counted`(
    ) async throws {
        let browsed = try await Browsed.make()
        let fixture = browsed.fixture
        let actor = try #require(try await Int64(browsed.actor("Browser")))
        let other = try #require(try await Int64(browsed.actor("Other")))
        func row(_ minute: Int, _ actor: Int64, _ destination: Int64?, _ connections: Int, sent: Int64?) -> Columns {
            FlowRows.columns([
                "minute": FlowRows.minute + minute * 60, "source": 0, "actor": actor, "session": nil,
                "destination": destination, "connections": connections, "exact_starts": 1, "ended": 1,
                "bytes_sent": sent, "bytes_received": sent.map { $0 / 2 },
                "bytes_known": sent == nil ? 0 : connections, "bytes_unknown": sent == nil ? connections : 0,
            ])
        }
        try await insert([
            row(0, actor, 2, 3, sent: 10), row(0, actor, 3, 2, sent: 5_000_000_000), row(0, actor, nil, 4, sent: nil),
            row(0, other, 3, 7, sent: 8),
            row(1, actor, 3, 1, sent: .max), row(1, actor, 2, 1, sent: 1),
            row(2, actor, 1, 6, sent: 1), row(3, actor, 3, 1, sent: nil),
        ], into: "flow_minute", fixture)
        try await fixture.store.scrubFarEnds(of: browsed.browser)
        #expect(try await fixture.rows("""
        SELECT (minute - \(FlowRows.minute)) / 60, actor, destination, connections, exact_starts, ended, bytes_sent,
          bytes_received, bytes_known, bytes_unknown FROM flow_minute ORDER BY minute, actor
        """) == [
            ["0", "\(actor)", "1", "9", "3", "3", "5000000010", "2500000005", "5", "4"],
            ["0", "\(other)", "3", "7", "1", "1", "8", "4", "7", "0"],
            ["1", "\(actor)", "1", "2", "2", "2", "\(Int64.max)", "\(Int64.max / 2)", "2", "0"],
            ["2", "\(actor)", "1", "6", "1", "1", "1", "0", "6", "0"],
            ["3", "\(actor)", "1", "1", "1", "1", "NULL", "NULL", "0", "1"],
        ])
    }

    @Test func `the browser's hours are folded into the class not kept, with no service named`() async throws {
        let browsed = try await Browsed.make()
        let fixture = browsed.fixture
        let actor = try #require(try await Int64(browsed.actor("Browser")))
        let other = try #require(try await Int64(browsed.actor("Other")))
        func row(_ hour: Int, _ actor: Int64, _ group: Int, _ service: String?) -> Columns {
            FlowRows.columns([
                "hour": FlowRows.hour + hour * 3600, "source": 0, "actor": actor, "session": nil, "class": group,
                "service_key": service, "connections": 2, "exact_starts": 1, "ended": 1,
                "bytes_sent": 100, "bytes_received": 50, "bytes_known": 1, "bytes_unknown": 1,
            ])
        }
        try await insert([
            row(0, actor, 2, "example-code-host"), row(0, actor, 0, nil), row(0, actor, 3, nil),
            row(0, other, 2, "example-code-host"), row(5, actor, 4, nil), row(9, actor, 3, nil),
        ], into: "flow_hour", fixture)
        try await fixture.store.scrubFarEnds(of: browsed.browser)
        #expect(try await fixture.rows("""
        SELECT (hour - \(FlowRows.hour)) / 3600, actor, class, service_key, connections, bytes_sent, bytes_unknown
        FROM flow_hour ORDER BY hour, actor
        """) == [
            ["0", "\(actor)", "3", "NULL", "6", "300", "3"],
            ["0", "\(other)", "2", "example-code-host", "2", "100", "1"],
            ["5", "\(actor)", "3", "NULL", "2", "100", "1"],
            ["9", "\(actor)", "3", "NULL", "2", "100", "1"],
        ])
    }

    /// Minutes outlive a browser's connections by a day, and other actors' contacts and connections.
    @Test func `a shared destination only a minute still names takes its times from that minute`() async throws {
        let browsed = try await Browsed.make()
        let fixture = browsed.fixture
        let other = try #require(try await Int64(browsed.actor("Other")))
        try await insert([FlowRows.columns([
            "minute": FlowRows.minute + 60, "source": 0, "actor": other, "session": nil, "destination": 3,
            "connections": 1, "exact_starts": 0, "ended": 0, "bytes_sent": nil, "bytes_received": nil,
            "bytes_known": 0, "bytes_unknown": 1,
        ])], into: "flow_minute", fixture)
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: "DELETE FROM flow WHERE actor = \(other)")
            try connection.execute(sql: "DELETE FROM contact WHERE actor = \(other)")
        }
        try await fixture.store.scrubFarEnds(of: browsed.browser)
        #expect(try await fixture.rows("SELECT first_seen, last_seen FROM destination WHERE id > 1") == [
            ["60.0", "60.0"],
        ])
    }

    @Test func `byte sums are held at the largest number rather than overflowing`() {
        #expect(RollUpTotal.sum(high: nil, low: nil) == nil)
        let cases: [([Int64], Int64)] = [
            ([0, 7], 7), ([1, 1], 4_294_967_297), ([0, 8_589_934_592], 8_589_934_592),
            ([2_147_483_647, 4_294_967_294], .max - 1), ([2_147_483_647, 4_294_967_295], .max),
            ([2_147_483_647, 4_294_967_296], .max), ([2_147_483_648, 0], .max), ([.max, .max], .max),
        ]
        for (halves, sum) in cases {
            #expect(RollUpTotal.sum(high: halves[0], low: halves[1]) == sum)
        }
    }
}
