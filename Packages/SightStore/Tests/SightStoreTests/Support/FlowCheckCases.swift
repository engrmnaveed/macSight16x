// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import Testing

/// A row of a flow table that is right but for one thing, and the CHECK that must refuse it.
struct CheckCase: Sendable, CustomTestStringConvertible {
    let table: String
    let constraint: String
    let label: String
    let changes: Columns

    var testDescription: String {
        "\(table).\(constraint): \(label)"
    }

    /// The fresh row of the table with the one thing changed.
    var row: Columns {
        FlowRows.fresh(table, changes)
    }
}

/// One case per CHECK of `flows-1`, at least: each breaks the named CHECK and no CHECK declared before it, so SQLite,
/// which reports the first CHECK a row breaks in the order they are declared, names it.
enum FlowCheckCases {
    static let start = FlowRows.start

    static func check(
        _ table: String,
        _ constraint: String,
        _ label: String,
        _ changes: KeyValuePairs<String, (any DatabaseValueConvertible)?>
    ) -> CheckCase {
        CheckCase(table: table, constraint: constraint, label: label, changes: FlowRows.columns(changes))
    }

    static func check(_ table: String, _ constraint: String, _ label: String, _ changes: Columns) -> CheckCase {
        CheckCase(table: table, constraint: constraint, label: label, changes: changes)
    }

    static var all: [CheckCase] {
        [run, actor, session, process, destination, flow, flowFacts, farEnd, gap, coverage, rollUps, progress]
            .flatMap(\.self)
    }

    static let run: [CheckCase] = [
        check("flow_run", "source_code", "a source with no code", ["source": 3]),
        check("flow_run", "offset_settled_flag", "a flag of 2", ["offset_settled": 2]),
        check("flow_run", "scope_code", "a scope with no code", ["scope": 2]),
        check("flow_run", "cov_existence_code", "a coverage with no code", ["cov_existence": 4]),
        check("flow_run", "cov_process_code", "a coverage with no code", ["cov_process": -1]),
        check("flow_run", "cov_remote_code", "a coverage with no code", ["cov_remote": 4]),
        check("flow_run", "cov_host_code", "a coverage that is not a whole number", ["cov_host": 1.5]),
        check("flow_run", "cov_bytes_code", "a coverage with no code", ["cov_bytes": 4]),
        check("flow_run", "cov_start_end_code", "a coverage with no code", ["cov_start_end": 4]),
        check("flow_run", "cov_direction_code", "a coverage with no code", ["cov_direction": 4]),
        check("flow_run", "name_sources_bits", "a name source with no bit", ["name_sources": 8]),
        check("flow_run", "name_sources_bits", "a negative mask", ["name_sources": -1]),
        check("flow_run", "name_sources_bits", "a mask that is not a whole number", ["name_sources": 1.5]),
        check("flow_run", "can_enforce_flag", "a flag of 2", ["can_enforce": 2]),
        check("flow_run", "read_through_after_start", "read through before the start", ["read_through": start - 1]),
        check("flow_run", "latest_look_after_start", "a look before the start", ["latest_look": start - 1]),
        check("flow_run", "end_after_start", "an end before the start", ["ended": start - 1]),
    ]

    static let actor: [CheckCase] = [
        check("actor", "uuid_shape", "an identifier of 15 bytes", ["uuid": Data(repeating: 0xAB, count: 15)]),
        check("actor", "uuid_shape", "an identifier as text", ["uuid": "0123456789abcdef"]),
        check("actor", "kind_code", "a kind with no code", ["kind": 7]),
        check("actor", "key_kind_code", "a key kind with no code", ["key_kind": 5]),
        check("actor", "key_is_blob", "a key as text", ["key": "/Applications/Other.app"]),
        check("actor", "key_truncated_flag", "a flag of 2", ["key_truncated": 2]),
        check("actor", "name_truncated_flag", "a flag of 2", ["name_truncated": 2]),
        check("actor", "key_fits_kind", "a registry key marked as cut", [
            "kind": 1, "key_kind": 0, "key": Data("other-agent".utf8), "key_truncated": 1, "name": nil,
        ]),
        check("actor", "key_fits_kind", "macOS with a key", ["kind": 3, "key_kind": 3, "key": Data([1]), "name": nil]),
        check("actor", "key_fits_kind", "macOS with a cut key", [
            "kind": 3, "key_kind": 3, "key": Data(), "key_truncated": 1, "name": nil,
        ]),
        check("actor", "key_fits_kind", "not known for reason 4", [
            "kind": 6, "key_kind": 4, "key": Data([4]), "name": nil,
        ]),
        check("actor", "key_fits_kind", "not known for reason 3, which a key never holds", [
            "kind": 6, "key_kind": 4, "key": Data([3]), "name": nil,
        ]),
        check("actor", "key_fits_kind", "not known with two bytes", [
            "kind": 6, "key_kind": 4, "key": Data([1, 2]), "name": nil,
        ]),
        check("actor", "key_fits_kind", "not known, marked as cut", [
            "kind": 6, "key_kind": 4, "key": Data([1]), "key_truncated": 1, "name": nil,
        ]),
        check("actor", "kind_fits_key", "macOS keyed as an app", ["kind": 3]),
        check("actor", "kind_fits_key", "an agent keyed as an app", ["kind": 1]),
        check("actor", "kind_fits_key", "not known keyed as an app", ["kind": 6]),
        check("actor", "kind_fits_key", "an app keyed by the registry", [
            "kind": 0, "key_kind": 0, "key": Data("other-agent".utf8),
        ]),
        check("actor", "kind_fits_key", "an app keyed as a program", ["kind": 0, "key_kind": 2]),
        check("actor", "kind_fits_key", "an app keyed as macOS", [
            "kind": 0, "key_kind": 3, "key": Data(), "name": nil,
        ]),
        check("actor", "kind_fits_key", "an app keyed as not known", [
            "kind": 0, "key_kind": 4, "key": Data([1]), "name": nil,
        ]),
        check("actor", "no_name_for_system_or_not_known", "macOS with a stored name", [
            "kind": 3, "key_kind": 3, "key": Data(), "name": "macOS",
        ]),
        check("actor", "no_name_for_system_or_not_known", "an actor not known, with a stored name", [
            "kind": 6, "key_kind": 4, "key": Data([1]), "name": "Other",
        ]),
        check("actor", "name_truncated_with_name", "no name, marked as cut", ["name": nil, "name_truncated": 1]),
        check("actor", "last_seen_after_first", "last seen before first seen", ["last_seen": start - 1]),
    ]

    static let session: [CheckCase] = [
        check("session", "uuid_shape", "an identifier of 17 bytes", ["uuid": Data(repeating: 0x5B, count: 17)]),
        check("session", "root_pid_range", "a negative pid", ["root_pid": -1]),
        check("session", "rule_code", "a rule with no code", ["rule": 2]),
        check("session", "kind_code", "a kind with no code", ["kind": 2]),
        check("session", "kind_code", "a negative kind", ["kind": -1]),
        check("session", "chain_complete_flag", "a flag of 2", ["chain_complete": 2]),
        check("session", "project_path_truncated_flag", "a flag of 2", ["project_path_truncated": 2]),
        check("session", "project_none_flag", "a flag of 2", [
            "project_uuid": nil, "project_path": nil, "project_none": 2,
        ]),
        check("session", "project_unknown_code", "reason 4", [
            "project_uuid": nil, "project_path": nil, "project_unknown": 4,
        ]),
        check("session", "host_none_flag", "a flag of 2", ["host_name": nil, "host_none": 2]),
        check("session", "host_unknown_code", "reason 4", ["host_name": nil, "host_unknown": 4]),
        check("session", "first_seen_is_start_flag", "a flag of 2", ["first_seen_is_start": 2]),
        check("session", "end_exact_flag", "a flag of 2", [
            "end_last_seen": start + 50, "end_found_gone": start + 55, "end_exact": 2,
        ]),
        check("session", "not_own_outer", "its own outer session", ["outer": 10]),
        check("session", "id_positive", "an id of 0", ["id": 0]),
        check("session", "id_positive", "an id of -1, which a roll-up's key reads as no session", ["id": -1]),
        check("session", "project_uuid_shape", "a project of 15 bytes", [
            "project_uuid": Data(repeating: 7, count: 15),
        ]),
        check("session", "project_uuid_shape", "a project as text", ["project_uuid": "0123456789abcdef"]),
        check("session", "project_one_state", "a project and no project", ["project_none": 1]),
        check("session", "project_one_state", "a project and a reason", ["project_unknown": 2]),
        check("session", "project_one_state", "no project and a reason", [
            "project_uuid": nil, "project_path": nil, "project_none": 1, "project_unknown": 2,
        ]),
        check("session", "project_one_state", "nothing said of the project", [
            "project_uuid": nil, "project_path": nil,
        ]),
        check("session", "project_path_truncated_with_path", "no path, marked as cut", [
            "project_path": nil, "project_path_truncated": 1,
        ]),
        check("session", "host_one_state", "a host and no host", ["host_none": 1]),
        check("session", "host_one_state", "a host and a reason", ["host_unknown": 3]),
        check("session", "host_one_state", "no host and a reason", [
            "host_name": nil, "host_none": 1, "host_unknown": 1,
        ]),
        check("session", "host_one_state", "a name cleared with no reason", ["host_name": nil]),
        check("session", "end_whole", "a last sighting alone", ["end_last_seen": start + 50]),
        check("session", "end_whole", "found gone alone", ["end_found_gone": start + 55]),
        check("session", "end_whole", "an end with no time found gone", ["end_last_seen": start + 50, "end_exact": 0]),
        check("session", "end_whole", "an end with no exactness", [
            "end_last_seen": start + 50, "end_found_gone": start + 55,
        ]),
        check("session", "end_whole", "exactness with no end", ["end_exact": 0]),
        check("session", "found_gone_after_last_seen", "found gone before last seen", [
            "end_last_seen": start + 50, "end_found_gone": start + 49, "end_exact": 0,
        ]),
    ]

    /// A process whose signature is not known: every column of the fact is NULL.
    static let unknownSigning = FlowRows.columns([
        "signing_id": nil, "team_id": nil, "platform": nil, "ad_hoc": nil, "validity": nil,
    ])

    static func signing(_ changes: KeyValuePairs<String, (any DatabaseValueConvertible)?>) -> Columns {
        unknownSigning.merging(FlowRows.columns(changes)) { $1 }
    }

    static let process: [CheckCase] = [
        check("process", "pid_range", "a negative pid", ["pid": -1]),
        check("process", "path_truncated_flag", "a flag of 2", ["path_truncated": 2]),
        check("process", "path_unknown_code", "reason 4", ["path": nil, "path_unknown": 4]),
        check("process", "name_truncated_flag", "a flag of 2", ["name_truncated": 2]),
        check("process", "name_unknown_code", "reason 4", ["name": nil, "name_unknown": 4]),
        check("process", "signing_id_truncated_flag", "a flag of 2", ["signing_id_truncated": 2]),
        check("process", "team_id_truncated_flag", "a flag of 2", ["team_id_truncated": 2]),
        check("process", "platform_flag", "a flag of 2", ["platform": 2]),
        check("process", "ad_hoc_flag", "a flag of 2", ["ad_hoc": 2]),
        check("process", "validity_code", "a validity with no code", ["validity": 4]),
        check("process", "signing_unknown_code", "reason 4", signing(["signing_unknown": 4])),
        check("process", "parent_pid_range", "a negative parent pid", ["parent_pid": -1]),
        check("process", "parent_unknown_code", "reason 4", [
            "parent_pid": nil, "parent_start": nil, "parent_unknown": 4,
        ]),
        check("process", "account_code", "an account with no code", ["account": 2]),
        check("process", "account_unknown_code", "reason 4", ["account": nil, "account_unknown": 4]),
        check("process", "exit_exact_flag", "a flag of 2", ["exit_time": start + 90, "exit_exact": 2]),
        check("process", "path_known_or_reason", "neither a path nor a reason", ["path": nil]),
        check("process", "path_known_or_reason", "a path and a reason", ["path_unknown": 1]),
        check("process", "path_truncated_with_path", "no path, marked as cut", [
            "path": nil, "path_unknown": 2, "path_truncated": 1,
        ]),
        check("process", "name_known_or_reason", "neither a name nor a reason", ["name": nil]),
        check("process", "name_known_or_reason", "a name and a reason", ["name_unknown": 3]),
        check("process", "name_truncated_with_name", "no name, marked as cut", [
            "name": nil, "name_unknown": 2, "name_truncated": 1,
        ]),
        check("process", "signing_known_or_reason", "neither a signature nor a reason", unknownSigning),
        check("process", "signing_known_or_reason", "a signature and a reason", ["signing_unknown": 2]),
        check("process", "signing_whole", "a signature with no platform flag", ["platform": nil]),
        check("process", "signing_whole", "a signature with no ad hoc flag", ["ad_hoc": nil]),
        check("process", "signing_whole", "a signature with no validity", ["validity": nil]),
        check("process", "signing_whole", "a validity with no signature", signing([
            "signing_unknown": 1, "validity": 0,
        ])),
        check("process", "signing_whole", "a team with no signature", signing([
            "signing_unknown": 1, "team_id": "EXAMPLETEAM",
        ])),
        check("process", "signing_whole", "a platform flag with no signature", signing([
            "signing_unknown": 1, "platform": 0,
        ])),
        check("process", "signing_whole", "an ad hoc flag with no signature", signing([
            "signing_unknown": 1, "ad_hoc": 0,
        ])),
        check("process", "signing_id_truncated_with_id", "no identifier, marked as cut", signing([
            "signing_unknown": 1, "signing_id_truncated": 1,
        ])),
        check("process", "team_id_truncated_with_id", "no team, marked as cut", [
            "team_id": nil, "team_id_truncated": 1,
        ]),
        check("process", "parent_known_or_reason", "neither a parent nor a reason", [
            "parent_pid": nil, "parent_start": nil,
        ]),
        check("process", "parent_known_or_reason", "a parent and a reason", ["parent_unknown": 2]),
        check("process", "parent_whole", "a parent's pid with no start", ["parent_start": nil]),
        check("process", "parent_whole", "a parent's start with no pid", ["parent_pid": nil, "parent_unknown": 2]),
        check("process", "account_known_or_reason", "a zero in place of an unknown", ["account_unknown": 2]),
        check("process", "account_known_or_reason", "neither an account nor a reason", ["account": nil]),
        check("process", "exit_whole", "an exit with no exactness", ["exit_time": start + 90]),
        check("process", "exit_whole", "exactness with no exit", ["exit_exact": 1]),
    ]

    static let destination: [CheckCase] = [
        check("destination", "key_is_blob", "a key as text", ["key": "\u{01}abcd"]),
        check("destination", "key_shape", "an address of three bytes", ["key": Data([1, 198, 51, 100])]),
        check("destination", "key_shape", "an address of eight bytes", [
            "key": Data([1] + Array(repeating: 9, count: 8)),
        ]),
        check("destination", "key_shape", "this Mac with a one-byte port", ["key": Data([2, 1])]),
        check("destination", "key_shape", "this Mac with a three-byte port", ["key": Data([2, 1, 0xBB, 0])]),
        check("destination", "key_shape", "a bound host with no name", ["key": Data([3])]),
        check("destination", "key_shape", "not kept with a payload", ["key": Data([4, 0])]),
        check("destination", "key_shape", "kind 5", ["key": Data([5, 198, 51, 100, 9])]),
        check("destination", "key_shape", "kind 0", ["key": Data([0, 198, 51, 100, 9])]),
        check("destination", "key_shape", "an empty key", ["key": Data()]),
        check("destination", "address_not_ipv4_mapped", "an IPv4-mapped address", [
            "key": Data([1] + Array(repeating: 0, count: 10) + [0xFF, 0xFF, 198, 51, 100, 9]),
        ]),
        check("destination", "id_positive", "an id of 0", ["id": 0]),
        check("destination", "id_positive", "an id of -1, which a roll-up's key reads as no destination", ["id": -1]),
        check("destination", "last_seen_after_first", "last seen before first seen", ["last_seen": start - 1]),
        check("contact", "last_seen_after_first", "last seen before first seen", ["last_seen": start - 1]),
    ]
}
