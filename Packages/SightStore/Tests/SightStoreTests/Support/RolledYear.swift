// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightActorsSessions
import SightCore
import SightFlows
import SightNet
@testable import SightStore

/// A day made up for measuring, by what an hour of it counts.
struct RolledDay {
    let name: String

    /// The hours of the day in which anything connects, and the connections in each.
    let hours: Int
    let connections: Int

    /// The apps that connect in an hour, and the agents' sessions. Every hour has other sessions than the one before,
    /// which is the most there can be.
    let apps: Int
    let sessions: Int

    /// How many services the knowledge base names each app and each session reaches in an hour, beside this Mac and
    /// places it does not name. None while no provider binds a host to a connection.
    let services: Int

    /// Whether the provider reports bytes.
    let hasBytes: Bool

    /// The heavy day of the ticket: 10,000 connections an hour from 60 agent sessions and 40 apps, 14 hours long.
    static func large(services: Int, hasBytes: Bool) -> RolledDay {
        RolledDay(
            name: "large", hours: 14, connections: 10000, apps: 40, sessions: 60, services: services, hasBytes: hasBytes
        )
    }

    /// A working day: 2,700 connections an hour, as spike S7 counted, for ten hours. The apps and the sessions are a
    /// guess.
    static func ordinary(services: Int, hasBytes: Bool) -> RolledDay {
        RolledDay(
            name: "ordinary", hours: 10, connections: 2700, apps: 20, sessions: 6, services: services,
            hasBytes: hasBytes
        )
    }

    /// The rows an hour has: for each app and each session one for every kind of place it reached.
    var rowsAnHour: Int {
        (apps + sessions) * (2 + services)
    }
}

/// A year of such days, as the jobs leave it: the hours, the sessions they name, and a minute of coverage for each
/// minute of the year.
struct RolledYear {
    static let days = 365

    let fixture: FlowStoreFixture
    let day: RolledDay

    /// Writes the year. The hours are written with the job's own statement, each when a quarter of it is over and
    /// again when all of it is, in no order.
    init(_ day: RolledDay) async throws {
        fixture = try await FlowStoreFixture.make()
        self.day = day
        let apps = try await writeApps()
        for number in 0 ..< Self.days {
            let sessions = try await writeSessions(on: number)
            try await writeHours(on: number, apps: apps, sessions: sessions)
            try await fixture.observe(minutes: Int64(number) * 1440 ..< Int64(number + 1) * 1440)
        }
        try await fixture.flows.pool.writeWithoutTransaction { _ = try $0.checkpoint(.truncate) }
    }

    struct Sizes: Sendable {
        /// The pages of each table with its indexes, by the table's name.
        let bytes: [String: Int]
        let hours: Int
        let sessions: Int
    }

    /// What the year takes, and how many rows its hours and sessions have.
    func sizes() async throws -> Sizes {
        try await fixture.flows.pool.read { connection in
            let rows = try Row.fetchAll(connection, sql: """
            SELECT tbl_name, sum(pgsize) AS bytes FROM dbstat JOIN sqlite_schema ON sqlite_schema.name = dbstat.name
            GROUP BY tbl_name
            """)
            let bytes = rows.map { ($0["tbl_name"] as String, $0["bytes"] as Int) }
            return try Sizes(
                bytes: Dictionary(uniqueKeysWithValues: bytes),
                hours: Int.fetchOne(connection, sql: "SELECT count(*) FROM flow_hour") ?? 0,
                sessions: Int.fetchOne(connection, sql: "SELECT count(*) FROM session") ?? 0
            )
        }
    }

    // MARK: - Writing

    /// One connection of each app, taken away again, for the actors' rows.
    private func writeApps() async throws -> [Int64] {
        let flows = try (0 ..< day.apps).map { number in
            var flow = try MadeFlow(1, Made.app(named: "Example App \(number)", 5000 + Int32(number)))
            flow.identifier = Made.id(number)
            return try flow.opened(fixture.looks)
        }
        try await fixture.store.write(FlowBatch(changes: flows))
        return try await fixture.flows.pool.write { connection in
            try connection.execute(sql: "DELETE FROM flow; DELETE FROM process; DELETE FROM contact")
            return try Int64.fetchAll(connection, sql: "SELECT id FROM actor ORDER BY id")
        }
    }

    /// A day's sessions, hour after hour. Their paths and host apps' names are gone, as they are after 30 days.
    private func writeSessions(on number: Int) async throws -> [(id: Int64, actor: Int64)] {
        let sessions = try (0 ..< day.hours * day.sessions).map { try session($0, on: number) }
        try await fixture.store.write(FlowBatch(sessions: sessions))
        return try await fixture.flows.pool.read { connection in
            try Row.fetchAll(connection, sql: """
            SELECT id, actor FROM (SELECT id, actor FROM session ORDER BY id DESC LIMIT \(sessions.count)) ORDER BY id
            """).map { ($0["id"], $0["actor"]) }
        }
    }

    private func session(_ index: Int, on number: Int) throws -> FlowSession {
        let started = number * 86400 + index / day.sessions * 3600
        let process = ProcessKey(
            pid: Int32(10000 + index),
            startMicroseconds: Int64(1_796_342_000 + started) * 1_000_000
        )
        var session = MadeSession()
        session.root = SessionRoot(
            process: process,
            agent: AgentKey(rawValue: "example-agent-\(index % 3)"),
            rule: .codeSignature
        )
        session.project = try .known(FlowProject(id: ProjectID(rawValue: UUID()), path: nil))
        session.firstSeen = Double(started)
        session.end = (Double(started + 3000), Double(started + 3005))
        return try session.session()
    }

    private func writeHours(on number: Int, apps: [Int64], sessions: [(id: Int64, actor: Int64)]) async throws {
        try await fixture.flows.pool.write { connection in
            let store = try FlowRollUps.store(.hour, connection)
            for hour in 0 ..< day.hours {
                let own = sessions[hour * day.sessions ..< (hour + 1) * day.sessions]
                var keys: [RollUpKey] = []
                for place in places {
                    keys += apps.map { RollUpKey(source: 0, actor: $0, session: nil, place: place) }
                    keys += own.map { RollUpKey(source: 0, actor: $0.actor, session: $0.id, place: place) }
                }
                let start = Made.minute + Int64(number * 24 + hour) * 3600
                for share in [4, 1] {
                    let counts = counts(connections: day.connections / share / keys.count)
                    for key in keys.shuffled() {
                        try store.execute(arguments: (key.columns(from: start) + counts.columns).arguments)
                    }
                }
            }
        }
    }

    private var places: [RollUpKey.Place] {
        let unnamed = [DestinationClass.unrecognized, .thisMac].map { RollUpKey.Place.kind($0.code, service: nil) }
        return unnamed + (0 ..< day.services).map {
            .kind(DestinationClass.service.code, service: "example-svc-\($0 + 10)")
        }
    }

    private func counts(connections: Int) -> RollUpCounts {
        var counts = RollUpCounts()
        counts.connections = Int64(max(1, connections))
        counts.ended = counts.connections
        if day.hasBytes {
            counts.exactStarts = counts.connections
            counts.bytesKnown = counts.connections
            counts.bytesSent = counts.connections * 20000
            counts.bytesReceived = counts.connections * 400_000
        } else {
            counts.bytesUnknown = counts.connections
        }
        return counts
    }
}
