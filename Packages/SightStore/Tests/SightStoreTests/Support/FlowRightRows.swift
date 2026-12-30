// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import Testing

/// A right row of a flow table, and what it shows the schema accepts.
struct RightRow: Sendable, CustomTestStringConvertible {
    let table: String
    let label: String
    let changes: Columns

    var testDescription: String {
        "\(table): \(label)"
    }

    var row: Columns {
        FlowRows.fresh(table, changes)
    }
}

/// Right rows for every table, beyond the graph: each state a fact can be in, and the values in use for what Sight does
/// not keep (unknown code 3, destination kind 0x04, the roll-up class "not kept").
enum FlowRightRows {
    static let start = FlowRows.start

    static func right(
        _ table: String,
        _ label: String,
        _ changes: KeyValuePairs<String, (any DatabaseValueConvertible)?> = [:]
    ) -> RightRow {
        RightRow(table: table, label: label, changes: FlowRows.columns(changes))
    }

    static func right(_ table: String, _ label: String, _ changes: Columns) -> RightRow {
        RightRow(table: table, label: label, changes: changes)
    }

    static func notKnownActor(_ reason: UInt8) -> RightRow {
        right("actor", "not known, reason \(reason)", ["kind": 6, "key_kind": 4, "key": Data([reason]), "name": nil])
    }

    static func unknownProject(_ reason: Int) -> RightRow {
        right("session", "a project not known, reason \(reason)", [
            "project_uuid": nil, "project_path": nil, "project_unknown": reason,
        ])
    }

    static let records: [RightRow] = [
        right("flow_run", "the sampling provider, after a look"),
        right("flow_run", "before the first look", ["latest_look": nil]),
        right("flow_run", "a look ahead of what was read", ["latest_look": start + 125]),
        right("flow_run", "ended", ["ended": start + 120]),
        right("flow_run", "a provider with exact times", ["source": 1, "latest_look": nil]),
        right("flow_run", "demo", ["source": 2]),
        right("flow_run", "a name source in the room left for later", ["name_sources": 128 | 7]),
        right("actor", "an app"),
        right("actor", "an app whose key and name were cut", ["key_truncated": 1, "name_truncated": 1]),
        right("actor", "an agent by registry key", ["kind": 1, "key_kind": 0, "key": Data("other".utf8), "name": nil]),
        right("actor", "a bot with the registry's name", [
            "kind": 2, "key_kind": 0, "key": Data("bot".utf8), "name": "Example Bot",
        ]),
        right("actor", "a program", [
            "kind": 5, "key_kind": 2, "key": Data("/usr/local/bin/tool".utf8), "name": "tool",
        ]),
        right("actor", "a program by a path that names nothing", [
            "kind": 5, "key_kind": 2, "key": Data("/".utf8), "name": nil,
        ]),
        right("actor", "a possible agent, by its program", [
            "kind": 4, "key_kind": 2, "key": Data("/opt/agent".utf8), "name": "agent",
        ]),
        right("actor", "a possible agent, by its app", ["kind": 4]),
        right("actor", "macOS", ["kind": 3, "key_kind": 3, "key": Data(), "name": nil]),
        notKnownActor(1), notKnownActor(2),
        right("session", "a session with its project and host"),
        right("session", "a bot's, with no outer session", ["kind": 1, "outer": nil]),
        right("session", "matched by its executable's path", ["rule": 1]),
        right("session", "a project whose path was cleared", ["project_path": nil]),
        right("session", "a project with no identifier", ["project_uuid": nil, "project_path_truncated": 1]),
        right("session", "no project", ["project_uuid": nil, "project_path": nil, "project_none": 1]),
        unknownProject(1), unknownProject(2), unknownProject(3),
        right("session", "no host", ["host_name": nil, "host_none": 1]),
        right("session", "a host name not kept", ["host_name": nil, "host_unknown": 3]),
        right("session", "ended", ["end_last_seen": start + 50, "end_found_gone": start + 55, "end_exact": 0]),
        right("session", "a program with no team", ["root_team_id": nil]),
        right("session", "a program's text cut", [
            "root_path_truncated": 1, "root_signing_id_truncated": 1, "root_team_id_truncated": 1,
        ]),
        right("session", "a program's path not covered", ["root_path": nil, "root_path_unknown": 1]),
        right("session", "a program's path not reported", ["root_path": nil, "root_path_unknown": 2]),
        right("session", "a program's path let go of", ["root_path": nil, "root_path_unknown": 3]),
        right("session", "a program's signature not covered", FlowCheckCases.rootSigning(["root_signing_unknown": 1])),
        right("session", "a program's signature not reported", FlowCheckCases.rootSigning([
            "root_signing_unknown": 2,
        ])),
        right("session", "a program that nobody signed", FlowRows.rootSignedByNobody),
        right("process", "a program that nobody signed", FlowRows.signedByNobody),
        right("process", "every fact known"),
        right("process", "no team", ["team_id": nil]),
        right("process", "cut text", ["path_truncated": 1, "name_truncated": 1, "signing_id_truncated": 1]),
        right("process", "a path not covered", ["path": nil, "path_unknown": 1]),
        right("process", "a name not reported", ["name": nil, "name_unknown": 2]),
        right("process", "a signature not kept", FlowCheckCases.signing(["signing_unknown": 3])),
        right("process", "a parent not reported", ["parent_pid": nil, "parent_start": nil, "parent_unknown": 2]),
        right("process", "another account", ["account": 1]),
        right("process", "an account not covered", ["account": nil, "account_unknown": 1]),
        right("process", "exited", ["exit_time": start + 90, "exit_exact": 1]),
        right("process", "no session", ["session": nil]),
        right("destination", "an IPv4 address"),
        right("destination", "an IPv6 address", [
            "key": Data([1, 0x20, 0x01, 0x0D, 0xB8] + Array(repeating: 0, count: 11) + [1]),
        ]),
        right("destination", "this Mac, a port", ["key": Data([2, 0x1F, 0x90])]),
        right("destination", "a bound host", ["key": Data([3]) + Data("api.example.com".utf8)]),
        right("contact", "a contact"),
    ]

    static let flows: [RightRow] = [
        right("flow", "open, still sighted"),
        right("flow", "open, its holder not read whole", ["sighted": 0]),
        right("flow", "from a provider with exact times", ["run": 2, "sighted": nil]),
        right("flow", "ended exactly, with its counts", FlowCheckCases.merged(
            FlowRows.columns(["end_time": start + 115, "end_exact": 1, "end_in_gap": 0]),
            FlowCheckCases.knownBytes
        )),
        right("flow", "ended at its last sighting", ["end_time": start + 110, "end_exact": 0, "end_in_gap": 0]),
        right("flow", "ended inside a gap, counts not reported", [
            "end_time": start + 130, "end_exact": 0, "end_in_gap": 1, "bytes_unknown": 2,
        ]),
        right("flow", "a browser's: far end not kept", FlowCheckCases.farEndNotKept),
        right("flow", "no session", ["session": nil, "chain_complete": nil, "root_running": nil]),
        right("flow", "a root's state not reported", ["root_running": nil, "root_running_unknown": 2]),
        right("flow", "a tool named by its process", ["tool": 1]),
        right("flow", "a tool not known", ["tool": 2, "tool_unknown": 1]),
        right("flow", "no process reported", ["process": nil, "process_unknown": 2]),
        right("flow", "a host from the flow, cut", FlowCheckCases.merged(
            FlowCheckCases.knownHost,
            FlowRows.columns(["host_truncated": 1])
        )),
        right("flow", "IPv6 ends", [
            "local_address": Data([0x20, 0x01, 0x0D, 0xB8] + Array(repeating: 0, count: 11) + [2]),
            "remote_address": Data([0x20, 0x01, 0x0D, 0xB8] + Array(repeating: 0, count: 11) + [3]),
        ]),
        right("flow", "ports 0 and 65535", ["local_port": 0, "remote_port": 65535]),
        right("flow", "a direction not reported", ["direction": nil, "direction_unknown": 2]),
        right("flow", "first contact not yet known", [
            "new_for_actor": nil, "new_for_actor_unknown": 2, "new_for_mac": nil, "new_for_mac_unknown": 2,
        ]),
        right("flow", "new for the actor only", ["new_for_mac": 0]),
        right("flow", "joined in a gap, after the wait, revised", ["join_flags": 22, "strength": 2]),
        right("flow", "remembered, provisional", ["join_flags": 1, "strength": 1]),
        right("flow", "may have lost a session", [
            "join_flags": 8, "session": nil, "chain_complete": nil, "root_running": nil, "strength": 2,
        ]),
        right("flow", "a destination not reported", ["destination": nil, "destination_unknown": 2]),
        right("flow", "a far end not reported", [
            "remote_address": nil, "remote_port": nil, "remote_unknown": 2,
            "destination": nil, "destination_unknown": 2,
        ]),
        right("flow", "an exact start", ["first_seen_is_start": 1]),
        right("flow", "a transport in the room left for later", ["transport": 7]),
        right("flow", "a host source in the room left for later", FlowCheckCases.merged(
            FlowCheckCases.knownHost,
            FlowRows.columns(["host_source": 7])
        )),
        right("flow_gap", "a gap of the process stream"),
        right("flow_gap", "a reason not known yet, inside the room left", ["reason": 15]),
        right("flow_gap", "a subscriber that fell behind", ["stream": 0, "reason": 4]),
        right("flow_gap", "a gap of no length", ["finish": start + 200]),
        right("flow_coverage", "a minute of looks"),
        right("flow_coverage", "a provider with exact times", ["run": 2, "interval_ms": nil]),
        right("flow_coverage", "counts not reported", [
            "unreadable": nil, "unreadable_unknown": 2, "unreadable_max": nil,
            "over_limit": nil, "over_limit_unknown": 3, "over_limit_max": nil,
            "processes_over_limit": nil, "processes_over_limit_unknown": 1,
        ]),
        right("flow_coverage", "a highest count from earlier in the minute", [
            "unreadable": nil, "unreadable_unknown": 2, "unreadable_max": 3,
        ]),
        right("flow_coverage", "switched off", ["state": 2]),
        right("flow_coverage", "a state in the room left for later", ["state": 7]),
        right("flow_minute", "one connection"),
        right("flow_minute", "no session", ["session": nil]),
        right("flow_minute", "counts known", FlowCheckCases.countedBytes),
        right("flow_minute", "three connections", FlowCheckCases.threeConnections),
        right("flow_minute", "a browser's", ["destination": FlowRows.notKept]),
        right("flow_minute", "a destination not known", ["destination": nil]),
        right("flow_hour", "a service"),
        right("flow_hour", "unrecognized", ["class": 0, "service_key": nil]),
        right("flow_hour", "this Mac", ["class": 1, "service_key": nil, "session": nil]),
        right("flow_hour", "not kept", ["class": 3, "service_key": nil]),
        right("flow_hour", "not known", ["class": 4, "service_key": nil]),
        right("flow_hour", "a class in the room left for later", ["class": 15, "service_key": nil]),
        right("flow_hour", "a key of 64 bytes", ["service_key": String(repeating: "a1-", count: 21) + "z"]),
        right("flow_progress", "rolled through the last revision"),
        right("flow_progress", "nothing rolled", ["rolled_through_rev": nil]),
        right("flow_progress", "every job's place", [
            "next_rev": 9, "rolled_through_rev": 0, "retained_on": 20790, "retention_reference": start,
            "contacts_since": start, "erased_at": start,
        ]),
    ]

    static var all: [RightRow] {
        records + flows
    }
}
