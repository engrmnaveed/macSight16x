// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

/// What the browser scrub does to the roll-ups (store.md §15.8).
struct FlowStoreScrubRollUpTests {
    @Test func `the browser's minutes are folded into the destination not kept, and keep what they counted`(
    ) async throws {
        let browsed = try await Browsed.make()
        let fixture = browsed.fixture
        let actor = try await browsed.actor("Browser")
        let other = try await browsed.actor("Other")
        func row(_ minute: Int, _ actor: Int64, _ destination: Int64?, _ connections: Int, sent: Int64?) -> Columns {
            FlowRows.columns([
                "minute": FlowRows.minute + minute * 60, "source": 0, "actor": actor, "session": nil,
                "destination": destination, "connections": connections, "exact_starts": 1, "ended": 1,
                "bytes_sent": sent, "bytes_received": sent.map { $0 / 2 },
                "bytes_known": sent == nil ? 0 : connections, "bytes_unknown": sent == nil ? connections : 0,
            ])
        }
        try await browsed.insert([
            row(0, actor, 2, 3, sent: 10), row(0, actor, 3, 2, sent: 5_000_000_000), row(0, actor, nil, 4, sent: nil),
            row(0, other, 3, 7, sent: 8),
            row(1, actor, 3, 1, sent: .max), row(1, actor, 2, 1, sent: 1),
            row(2, actor, 1, 6, sent: 1), row(3, actor, 3, 1, sent: nil),
        ], into: "flow_minute")
        try await fixture.store.scrubFarEnds(of: [browsed.browser])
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

    /// They are kept for a year, and are all that is left of an app last used more than a month ago.
    @Test(arguments: [false, true])
    func `the browser's hours are folded into the class not kept, with no service named`(
        areTheyAllThatIsLeft: Bool
    ) async throws {
        let browsed = try await Browsed.make()
        let fixture = browsed.fixture
        let actor = try await browsed.actor("Browser")
        let other = try await browsed.actor("Other")
        if areTheyAllThatIsLeft {
            try await fixture.flows.pool.write { connection in
                try connection.execute(sql: "DELETE FROM flow WHERE actor = \(actor)")
                try connection.execute(sql: "DELETE FROM contact WHERE actor = \(actor)")
            }
        }
        func row(_ hour: Int, _ actor: Int64, _ group: Int, _ service: String?) -> Columns {
            FlowRows.columns([
                "hour": FlowRows.hour + hour * 3600, "source": 0, "actor": actor, "session": nil, "class": group,
                "service_key": service, "connections": 2, "exact_starts": 1, "ended": 1,
                "bytes_sent": 100, "bytes_received": 50, "bytes_known": 1, "bytes_unknown": 1,
            ])
        }
        try await browsed.insert([
            row(0, actor, 2, "example-code-host"), row(0, actor, 0, nil), row(0, actor, 3, nil),
            row(0, other, 2, "example-code-host"), row(5, actor, 4, nil), row(9, actor, 3, nil),
        ], into: "flow_hour")
        try await fixture.store.scrubFarEnds(of: [browsed.browser])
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
        let other = try await browsed.actor("Other")
        try await browsed.insert([FlowRows.columns([
            "minute": FlowRows.minute + 60, "source": 0, "actor": other, "session": nil, "destination": 3,
            "connections": 1, "exact_starts": 0, "ended": 0, "bytes_sent": nil, "bytes_received": nil,
            "bytes_known": 0, "bytes_unknown": 1,
        ])], into: "flow_minute")
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: "DELETE FROM flow WHERE actor = \(other)")
            try connection.execute(sql: "DELETE FROM contact WHERE actor = \(other)")
        }
        try await fixture.store.scrubFarEnds(of: [browsed.browser])
        #expect(try await fixture.rows("SELECT first_seen, last_seen FROM destination WHERE id > 1") == [
            ["60.0", "60.0"],
        ])
    }

    /// Retention deletes a connection a day before its minutes, and a contact on a day of its own.
    @Test func `a place only a minute of the browser's still names goes`() async throws {
        let browsed = try await Browsed.make()
        let fixture = browsed.fixture
        let browser = try await browsed.actor("Browser")
        try await browsed.insert([FlowRows.columns([
            "minute": FlowRows.minute, "source": 0, "actor": browser, "session": nil, "destination": 2,
            "connections": 1, "exact_starts": 0, "ended": 0, "bytes_sent": nil, "bytes_received": nil,
            "bytes_known": 0, "bytes_unknown": 1,
        ])], into: "flow_minute")
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: "DELETE FROM flow WHERE actor = \(browser)")
            try connection.execute(sql: "DELETE FROM contact WHERE actor = \(browser)")
        }
        try await fixture.store.scrubFarEnds(of: [browsed.browser])
        #expect(try await fixture.rows("SELECT hex(key) FROM destination WHERE id > 1") == [["01CB007108"]])
        #expect(try await fixture.rows("SELECT destination, connections FROM flow_minute") == [["1", "1"]])
    }

    @Test func `byte sums are held at the largest number rather than overflowing`() {
        #expect(RollUpCounts.sum(high: nil, low: nil) == nil)
        let cases: [([Int64], Int64)] = [
            ([0, 7], 7), ([1, 1], 4_294_967_297), ([0, 8_589_934_592], 8_589_934_592),
            ([2_147_483_647, 4_294_967_294], .max - 1), ([2_147_483_647, 4_294_967_295], .max),
            ([2_147_483_647, 4_294_967_296], .max), ([2_147_483_648, 0], .max), ([.max, .max], .max),
        ]
        for (halves, sum) in cases {
            #expect(RollUpCounts.sum(high: halves[0], low: halves[1]) == sum)
        }
    }
}
