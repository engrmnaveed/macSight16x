// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// What the job writes and what it leaves, each rule by an example (store.md §15.10). `FlowRollUpWorldTests` holds
/// them all together.
struct FlowRollUpTests {
    // MARK: - What is written

    /// Rewriting every row of a minute would write its pages again each time one connection of it ends.
    @Test func `only a row that differs is written`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let mail = try Made.app(named: "Mail")
        let flow = try MadeFlow(1, mail)
        try await fixture.write(
            flow.opened(fixture.looks), MadeFlow.seen(2, at: 6, to: 8, mail).opened(fixture.looks),
            MadeFlow.seen(3, at: 7, Made.app(named: "Other", 5000)).opened(fixture.looks)
        )
        try await fixture.roll()
        try await fixture.noteWrites()
        var later = flow
        later.lastSeen = 70
        try await fixture.write(later.updated())
        try await fixture.roll(2)
        #expect(try await fixture.rows(RolledRows.written) == [], "seen again, it counts the same")
        try await fixture.write(flow.ended(at: 75).updated())
        try await fixture.roll(3)
        #expect(try await fixture.rows(RolledRows.written) == [
            ["UPDATE flow_hour", "1"], ["UPDATE flow_minute", "1"],
        ])
        #expect(try await fixture.rows(RolledRows.minutes) == [
            ["0", "Mail", "2", "1", "1"], ["0", "Mail", "3", "1", "0"], ["0", "Other", "2", "1", "0"],
        ])
    }

    // MARK: - Hours by class

    /// A host name that came with the connection is not what the class goes by: it may be one the program claimed.
    @Test func `an hour names a service only for a host that is the service's own`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let hosts = [MadeServices.ownHost, MadeServices.sharedHost, "elsewhere.example", "not a host"]
        var opened: [FlowChange] = []
        for number in UInt8(1) ... 5 {
            var flow = try MadeFlow.exact(number)
            flow.remote = .known(Made.address(number))
            flow.hostName = .known(ObservedHostName(
                name: ObservedString(MadeServices.ownHost),
                source: .tlsClientHello
            ))
            try opened.append(flow.opened(fixture.exact))
        }
        var thisMac = try MadeFlow.exact(6)
        thisMac.remote = .known(Endpoint(address: .ipv4(127, 0, 0, 1), port: 5432))
        var unknown = try MadeFlow.exact(7)
        unknown.remote = .unknown(.notReported)
        try opened += [
            thisMac.opened(fixture.exact), unknown.opened(fixture.exact),
            MadeFlow.exact(8).opened(fixture.exact, farEndNotKept: true),
        ]
        try await fixture.store.write(FlowBatch(changes: opened))
        // The first tier binds no host to a connection, so the keys a later one writes are put in place here.
        try await fixture.flows.pool.write { connection in
            for (index, host) in hosts.enumerated() {
                try connection.execute(
                    sql: "UPDATE destination SET key = ? WHERE key = ?",
                    arguments: [Data([0x03] + Array(host.utf8)), Data(Made.destination(UInt8(index + 1)).bytes)]
                )
            }
        }
        let span = Made.time(0) ..< Made.time(3600)
        let read = try await fixture.store.hours(in: span)
        try await fixture.roll()
        let stored = try await fixture.store.hours(in: span)
        #expect(Set(read.entries) == Set(stored.entries))
        #expect(try await fixture.rows("SELECT class, service_key, connections FROM flow_hour ORDER BY class") == [
            ["0", "NULL", "4"], ["1", "NULL", "1"], ["2", MadeServices.service, "1"], ["3", "NULL", "1"],
            ["4", "NULL", "1"],
        ])
        let named = stored.entries.filter { $0.serviceKey != nil }
        #expect(named.map(\.destinations) == [.known(.service)] && named.map(\.serviceKey) == [MadeServices.service])
    }

    @Test func `an hour keeps the class it was made with until it is made again`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.write(MadeFlow.exact(1).opened(fixture.exact))
        let key = try MadeServices.key(MadeServices.ownHost)
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: "UPDATE destination SET key = ? WHERE id = 2", arguments: [Data(key.bytes)])
        }
        try await fixture.roll()
        let later = FlowStore(
            database: fixture.flows.database,
            classifier: MadeServices.laterClassifier,
            clock: ContinuousClock()
        )
        try await later.scrubFarEnds(of: Made.unrelated)
        try await later.runJobs(at: Made.time(1800))
        let keys = "SELECT service_key FROM flow_hour"
        #expect(try await fixture.rows(keys) == [[MadeServices.service]])
        var flow = try MadeFlow.exact(1)
        flow.lastSeen = 9
        try await later.write(FlowBatch(changes: [flow.updated()]))
        try await later.runJobs(at: Made.time(2700))
        #expect(try await fixture.rows(keys) == [["example-later"]])
    }

    // MARK: - What is not made again

    /// The one connection still open would otherwise stand alone for its whole minute.
    @Test func `a minute and an hour that lost connections keep what they counted`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let mail = try Made.app(named: "Mail")
        let open = try MadeFlow.seen(1, at: 5, mail)
        try await fixture.write(
            open.opened(fixture.looks), MadeFlow.seen(2, at: 6, mail).opened(fixture.looks),
            MadeFlow.seen(3, at: 7, Made.app(named: "Other", 5000)).opened(fixture.looks)
        )
        try await fixture.roll()
        let before = try await (fixture.rows(RolledRows.minutes), fixture.rows(RolledRows.hours))
        let span = Made.time(0) ..< Made.time(3600)
        #expect(try await fixture.store.missingConnections(in: span) == [:])
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: "DELETE FROM flow WHERE first_seen > ?", arguments: [Made.time(5).stored])
        }
        try await fixture.write(open.ended(at: 90).updated())
        let tallies = try await fixture.store.minutes(in: span).entries.map(\.tally)
        #expect(tallies.map(\.connections).sorted() == [1, 2] && tallies.map(\.ended) == [0, 0])
        try await fixture.roll(2)
        #expect(try await fixture.rows(RolledRows.minutes) == before.0)
        #expect(try await fixture.rows(RolledRows.hours) == before.1)
        #expect(try await fixture.store.missingConnections(in: span) == [Made.minute: 2])
    }

    /// A connection may stay open longer than its minute, and even its hour, is kept.
    @Test(arguments: zip([31, 31.000001, 365, 365.000001], [["1", "1"], ["0", "1"], ["0", "1"], ["0", "0"]]))
    func `a minute or an hour past the time it is kept for is not made anew`(
        days: Double,
        made: [String]
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.write(MadeFlow.seen(1, at: 0).opened(fixture.looks))
        try await fixture.flows.pool.write { connection in
            try connection.execute(
                sql: "UPDATE flow_progress SET retention_reference = ?",
                arguments: [Made.time(days * 86400).stored]
            )
        }
        let span = Made.time(0) ..< Made.time(3600)
        let minutes = try await fixture.store.minutes(in: span).entries.count
        let hours = try await fixture.store.hours(in: span).entries.count
        #expect(made == ["\(minutes)", "\(hours)"])
        try await fixture.roll()
        #expect(try await fixture.rows("""
        SELECT (SELECT count(*) FROM flow_minute), (SELECT count(*) FROM flow_hour), rolled_through_rev
        FROM flow_progress
        """) == [made + ["1"]])
    }
}
