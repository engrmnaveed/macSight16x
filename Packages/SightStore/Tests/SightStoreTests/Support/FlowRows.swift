// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB

/// A row's columns and their values, for the flow tables' schema tests.
typealias Columns = [String: DatabaseValue]

/// A row to insert into one table.
struct TableRow: Sendable {
    let table: String
    let columns: Columns
}

/// Rows the flow tables accept, made up for tests: documentation addresses, made-up names and identifiers.
///
/// `graph` is a small world of ids 1 and 2 that every schema test starts from. `fresh` holds one more row per table,
/// id 10 where a table has ids, which references the graph and is not inserted by it: each check case changes one thing
/// in it, so that the row is right but for that one thing.
enum FlowRows {
    /// A whole hour of store time, in Unix seconds.
    static let start = 1_796_342_400.0

    /// The whole minute and hour `start` falls on.
    static let minute = 1_796_342_400
    static let hour = 1_796_342_400

    /// Every flow table, parents first: the order rows can be inserted in.
    static let tables = [
        "flow_run", "actor", "session", "process", "destination", "contact", "flow", "flow_gap", "flow_coverage",
        "flow_minute", "flow_hour", "flow_progress",
    ]

    static func columns(_ pairs: KeyValuePairs<String, (any DatabaseValueConvertible)?>) -> Columns {
        Dictionary(uniqueKeysWithValues: pairs.map { ($0.key, $0.value?.databaseValue ?? .null) })
    }

    /// Sixteen bytes, all the same: a made-up identifier.
    static func uuid(_ byte: UInt8) -> Data {
        Data(repeating: byte, count: 16)
    }

    /// 203.0.113.7, a documentation address, as the far end of every connection in the graph.
    static let remoteAddress = Data([203, 0, 113, 7])

    static let run = columns([
        "id": 1, "source": 0, "started": start, "read_through": start + 120, "latest_look": start + 115,
        "ended": nil, "stream_offset": 1_796_000_000.25, "offset_settled": 1, "scope": 0,
        "cov_existence": 1, "cov_process": 0, "cov_remote": 0, "cov_host": 3, "cov_bytes": 3, "cov_start_end": 1,
        "cov_direction": 2, "name_sources": 0, "can_enforce": 0,
    ])

    /// A provider with exact times: no looks, so no latest look and nothing sighted.
    static let exactRun = run.merging(columns([
        "id": 2, "source": 1, "latest_look": nil, "scope": 1, "cov_existence": 0, "cov_host": 0, "cov_bytes": 0,
        "cov_start_end": 0, "cov_direction": 0, "name_sources": 7, "can_enforce": 1,
    ])) { $1 }

    static let app = columns([
        "id": 1, "uuid": uuid(0xA1), "kind": 0, "key_kind": 1, "key": Data("/Applications/Example.app".utf8),
        "key_truncated": 0, "name": "Example", "name_truncated": 0, "first_seen": start, "last_seen": start + 60,
    ])

    static let agent = columns([
        "id": 2, "uuid": uuid(0xA2), "kind": 1, "key_kind": 0, "key": Data("example-agent".utf8),
        "key_truncated": 0, "name": nil, "name_truncated": 0, "first_seen": start, "last_seen": start + 60,
    ])

    static let session = columns([
        "id": 1, "uuid": uuid(0x51), "actor": 2, "root_pid": 4242, "root_start": 1_796_342_000_000_000,
        "agent_key": "example-agent", "rule": 0, "kind": 0, "outer": nil, "chain_complete": 1,
        "project_uuid": uuid(0x71), "project_path": "/Users/example/Projects/example", "project_path_truncated": 0,
        "project_none": 0, "project_unknown": nil, "host_name": "Terminal", "host_none": 0, "host_unknown": nil,
        "first_seen": start, "first_seen_is_start": 1, "end_last_seen": nil, "end_found_gone": nil, "end_exact": nil,
    ])

    /// What `flows-2` adds to a session: the program it was recognized by. The graph's session has none of it, as one
    /// from before.
    static let rootProgram = columns([
        "root_path": "/usr/local/bin/example-agent", "root_path_truncated": 0, "root_path_unknown": nil,
        "root_signing_id": "com.example.agent", "root_signing_id_truncated": 0,
        "root_team_id": "EXAMPLETEAM", "root_team_id_truncated": 0,
        "root_platform": 0, "root_ad_hoc": 0, "root_validity": 0, "root_signing_unknown": nil,
    ])

    static let process = columns([
        "id": 1, "pid": 4242, "start": 1_796_342_000_000_000,
        "path": "/usr/local/bin/example-agent", "path_truncated": 0, "path_unknown": nil,
        "name": "example-agent", "name_truncated": 0, "name_unknown": nil,
        "signing_id": "com.example.agent", "signing_id_truncated": 0, "team_id": "EXAMPLETEAM", "team_id_truncated": 0,
        "platform": 0, "ad_hoc": 0, "validity": 2, "signing_unknown": nil,
        "parent_pid": 4000, "parent_start": 1_796_341_000_000_000, "parent_unknown": nil,
        "account": 0, "account_unknown": nil, "actor": 2, "session": 1, "first_seen": start,
        "exit_time": nil, "exit_exact": nil,
    ])

    /// The graph's address. Destination 1 is the one row whose far end Sight does not keep, which the migration makes.
    static let address = columns([
        "id": 2, "key": Data([0x01]) + remoteAddress, "first_seen": start, "last_seen": start + 60,
    ])

    /// The id of the destination not kept, fixed by the migration.
    static let notKept = 1

    static let contact = columns(["actor": 2, "destination": 2, "first_seen": start, "last_seen": start + 60])

    /// An open connection the sampling provider saw, still sighted at its latest look.
    static let flow = columns([
        "id": 1, "connection": uuid(0xC1), "run": 1, "process": 1, "process_unknown": nil, "actor": 2, "session": 1,
        "strength": 0, "chain_complete": 1, "root_running": 1, "root_running_unknown": nil, "join_flags": 0,
        "tool": 0, "tool_unknown": nil, "transport": 0,
        "local_address": Data([192, 0, 2, 10]), "local_port": 50000, "local_unknown": nil,
        "remote_address": remoteAddress, "remote_port": 443, "remote_unknown": nil,
        "direction": 0, "direction_unknown": nil,
        "host": nil, "host_truncated": 0, "host_source": nil, "host_unknown": 1,
        "destination": 2, "destination_unknown": nil,
        "bytes_sent": nil, "bytes_received": nil, "bytes_unknown": 1,
        "first_seen": start + 5, "first_seen_is_start": 0, "last_seen": start + 110,
        "end_time": nil, "end_exact": nil, "end_in_gap": nil,
        "new_for_actor": 1, "new_for_actor_unknown": nil, "new_for_mac": 1, "new_for_mac_unknown": nil,
        "sighted": 1, "rev": 1,
    ])

    static let gap = columns([
        "source": 0, "stream": 0, "start": start + 60, "finish": start + 65, "reason": 2,
    ])

    static let coverage = columns([
        "run": 1, "minute": minute, "interval_ms": 5000, "state": 0,
        "unreadable": 0, "unreadable_unknown": nil, "unreadable_max": 0,
        "over_limit": 0, "over_limit_unknown": nil, "over_limit_max": 0,
        "processes_over_limit": 0, "processes_over_limit_unknown": nil,
    ])

    static let minuteRow = columns([
        "minute": minute, "source": 0, "actor": 2, "session": 1, "destination": 2,
        "connections": 1, "exact_starts": 0, "ended": 0,
        "bytes_sent": nil, "bytes_received": nil, "bytes_known": 0, "bytes_unknown": 1,
    ])

    static let hourRow = columns([
        "hour": hour, "source": 0, "actor": 2, "session": 1, "class": 0, "service_key": nil,
        "connections": 1, "exact_starts": 0, "ended": 0,
        "bytes_sent": nil, "bytes_received": nil, "bytes_known": 0, "bytes_unknown": 1,
    ])

    /// The world every schema test starts from, in an order its references allow.
    static let graph = [
        TableRow(table: "flow_run", columns: run), TableRow(table: "flow_run", columns: exactRun),
        TableRow(table: "actor", columns: app), TableRow(table: "actor", columns: agent),
        TableRow(table: "session", columns: session), TableRow(table: "process", columns: process),
        TableRow(table: "destination", columns: address),
        TableRow(table: "contact", columns: contact), TableRow(table: "flow", columns: flow),
        TableRow(table: "flow_gap", columns: gap), TableRow(table: "flow_coverage", columns: coverage),
        TableRow(table: "flow_minute", columns: minuteRow), TableRow(table: "flow_hour", columns: hourRow),
    ]

    /// One more right row per table, not in the graph, that the graph lets it reference.
    static let fresh: [String: Columns] = [
        "flow_run": run.merging(columns(["id": 10])) { $1 },
        "actor": app.merging(columns([
            "id": 10, "uuid": uuid(0xAA), "key": Data("/Applications/Other.app".utf8), "name": "Other",
        ])) { $1 },
        "session": session.merging(rootProgram) { $1 }
            .merging(columns(["id": 10, "uuid": uuid(0x5A), "root_pid": 5000, "outer": 1])) { $1 },
        "process": process.merging(columns(["id": 10, "pid": 5000])) { $1 },
        "destination": address.merging(columns(["id": 10, "key": Data([0x01, 198, 51, 100, 9])])) { $1 },
        "contact": contact.merging(columns(["actor": 1])) { $1 },
        "flow": flow.merging(columns(["id": 10, "connection": uuid(0xCA), "rev": 10])) { $1 },
        "flow_gap": gap.merging(columns(["stream": 1, "start": start + 200, "finish": start + 205])) { $1 },
        "flow_coverage": coverage.merging(columns(["minute": minute + 60])) { $1 },
        "flow_minute": minuteRow.merging(columns(["minute": minute + 60])) { $1 },
        "flow_hour": hourRow.merging(columns([
            "hour": hour + 3600, "class": 2, "service_key": "example-code-host",
        ])) { $1 },
        "flow_progress": columns(["id": 1, "next_rev": 2, "rolled_through_rev": 1]),
    ]

    /// The fresh row of a table with some columns changed.
    static func fresh(_ table: String, _ changes: Columns = [:]) -> Columns {
        (fresh[table] ?? [:]).merging(changes) { $1 }
    }

    /// Inserts a row; for `flow_progress`, which holds one row the migration made, updates it instead.
    static func write(_ table: String, _ columns: Columns, in connection: Database) throws {
        let names = columns.keys.sorted()
        let arguments = StatementArguments(columns.mapValues { $0 as (any DatabaseValueConvertible)? })
        if table == "flow_progress" {
            let assignments = names.map { "\($0) = :\($0)" }.joined(separator: ", ")
            try connection.execute(sql: "UPDATE flow_progress SET \(assignments) WHERE id = 1", arguments: arguments)
        } else {
            let list = names.joined(separator: ", ")
            let values = names.map { ":" + $0 }.joined(separator: ", ")
            try connection.execute(sql: "INSERT INTO \(table) (\(list)) VALUES (\(values))", arguments: arguments)
        }
    }

    static func insertGraph(in connection: Database) throws {
        for row in graph {
            try write(row.table, row.columns, in: connection)
        }
    }

    /// Runs some writes in a savepoint that is then rolled back, so each sees the graph alone.
    static func tryAlone(in connection: Database, _ body: () throws -> Void) throws {
        try connection.inSavepoint {
            try body()
            return .rollback
        }
    }
}
