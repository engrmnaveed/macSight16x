// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightFlows
import SightNet
@testable import SightStore

/// What the tests of the roll-ups ask for.
enum RolledRows {
    /// The stored minutes after the hour, each with who, the id of where, and its connections and those ended.
    static let minutes = """
    SELECT (minute - \(FlowRows.minute)) / 60, actor.name, flow_minute.destination, connections, ended
    FROM flow_minute JOIN actor ON actor.id = flow_minute.actor ORDER BY 1, 2, 3
    """

    /// The stored hours in the same way, with the class of where.
    static let hours = """
    SELECT (hour - \(FlowRows.hour)) / 3600, actor.name, class, service_key, connections, ended
    FROM flow_hour JOIN actor ON actor.id = flow_hour.actor ORDER BY 1, 2, 3
    """

    static let destinations = "SELECT id FROM destination ORDER BY id"

    /// What was written since `noteWrites`.
    static let written = "SELECT what, count(*) FROM written GROUP BY what ORDER BY what"
}

extension FlowStoreFixture {
    /// Runs the job. Each turn is a quarter of an hour after the one before.
    func roll(_ turn: Int = 1) async throws {
        try await store.runJobs(at: Made.time(Double(turn) * 900))
    }

    /// Has every row written to the roll-ups from here on noted in a table.
    func noteWrites() async throws {
        try await flows.pool.write { connection in
            try connection.execute(sql: "CREATE TABLE written (what TEXT)")
            for table in ["flow_minute", "flow_hour"] {
                for verb in ["INSERT", "UPDATE", "DELETE"] {
                    try connection.execute(sql: """
                    CREATE TRIGGER \(table)_\(verb) AFTER \(verb) ON \(table)
                    BEGIN INSERT INTO written VALUES ('\(verb) \(table)'); END
                    """)
                }
            }
        }
    }
}

extension Made {
    /// An identifier for a connection by a number that may be large.
    static func id(_ number: Int) -> ConnectionID {
        let low = withUnsafeBytes(of: UInt64(number).bigEndian, Array.init)
        return ConnectionID(rawValue: UUID(uuid: (
            0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, low[1], low[2], low[3], low[4], low[5], low[6], low[7]
        )))
    }

    /// An app by its name alone.
    static func app(named name: String, _ pid: Int32 = 4242, _ flags: JoinFlags = []) throws -> FlowAttribution {
        try app("/Applications/\(name).app", process: process(pid), joinFlags: flags)
    }
}

extension MadeFlow {
    /// The connection ended when it was last seen.
    func ended(at second: Double) throws -> MadeFlow {
        var flow = self
        flow.lastSeen = second
        flow.end = try FlowEnd(time: Made.time(second), isExact: false, isInsideGap: false)
        return flow
    }
}
