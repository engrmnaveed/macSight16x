// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB

extension FlowCheckCases {
    /// A connection that has ended, not inside a gap and not exactly.
    static let ended = FlowRows.columns(["end_time": start + 115, "end_exact": 0, "end_in_gap": 0])

    /// A connection whose byte counts are known.
    static let knownBytes = FlowRows.columns(["bytes_sent": 100, "bytes_received": 200, "bytes_unknown": nil])

    /// A connection with a host name.
    static let knownHost = FlowRows.columns(["host": "api.example.com", "host_source": 0, "host_unknown": nil])

    /// A browser's connection: neither end kept, no host, first contact not kept, and the destination not kept.
    static let farEndNotKept = FlowRows.columns([
        "local_address": nil, "local_port": nil, "local_unknown": 3,
        "remote_address": nil, "remote_port": nil, "remote_unknown": 3, "host_unknown": 3, "destination": 2,
        "new_for_actor": nil, "new_for_actor_unknown": 3, "new_for_mac": nil, "new_for_mac_unknown": 3,
    ])

    /// A connection whose first contact was not worked out, for the reason given, on both answers.
    static func firstContactUnknown(_ reason: Int) -> Columns {
        FlowRows.columns([
            "new_for_actor": nil, "new_for_actor_unknown": reason, "new_for_mac": nil, "new_for_mac_unknown": reason,
        ])
    }

    static func merged(_ parts: Columns...) -> Columns {
        parts.reduce(into: [:]) { $0.merge($1) { $1 } }
    }

    static let flow: [CheckCase] = [
        check("flow", "connection_shape", "an identifier of 15 bytes", [
            "connection": Data(repeating: 0xCB, count: 15),
        ]),
        check("flow", "connection_shape", "an identifier as text", ["connection": "0123456789abcdef"]),
        check("flow", "process_unknown_code", "reason 4", ["process": nil, "process_unknown": 4]),
        check("flow", "strength_code", "a strength with no code", ["strength": 4]),
        check("flow", "chain_complete_flag", "a flag of 2", ["chain_complete": 2]),
        check("flow", "root_running_flag", "a flag of 2", ["root_running": 2]),
        check("flow", "root_running_unknown_code", "reason 4", ["root_running": nil, "root_running_unknown": 4]),
        check("flow", "join_flags_bits", "a flag with no bit", ["join_flags": 32]),
        check("flow", "join_flags_bits", "a negative mask", ["join_flags": -1]),
        check("flow", "join_flags_bits", "a mask that is not a whole number", ["join_flags": 1.5]),
        check("flow", "tool_code", "a tool with no code", ["tool": 3]),
        check("flow", "tool_unknown_code", "reason 4", ["tool": 2, "tool_unknown": 4]),
        check("flow", "transport_code", "a transport with no code", ["transport": 3]),
        check("flow", "local_address_shape", "an address of three bytes", ["local_address": Data([192, 0, 2])]),
        check("flow", "local_address_shape", "an address as text", ["local_address": "abcd"]),
        check("flow", "local_port_range", "a port above 65535", ["local_port": 65536]),
        check("flow", "local_port_range", "a negative port", ["local_port": -1]),
        check("flow", "local_unknown_code", "reason 4", ["local_address": nil, "local_port": nil, "local_unknown": 4]),
        check("flow", "remote_address_shape", "an address of five bytes", [
            "remote_address": Data([203, 0, 113, 7, 0]),
        ]),
        check("flow", "remote_port_range", "a port above 65535", ["remote_port": 65536]),
        check("flow", "remote_unknown_code", "reason 4", [
            "remote_address": nil, "remote_port": nil, "remote_unknown": 4,
        ]),
        check("flow", "direction_code", "a direction with no code", ["direction": 2]),
        check("flow", "direction_unknown_code", "reason 4", ["direction": nil, "direction_unknown": 4]),
        check("flow", "host_truncated_flag", "a flag of 2", merged(knownHost, FlowRows.columns(["host_truncated": 2]))),
        check("flow", "host_source_code", "a source with no code", merged(
            knownHost,
            FlowRows.columns(["host_source": 3])
        )),
        check("flow", "host_unknown_code", "reason 4", ["host_unknown": 4]),
        check("flow", "destination_unknown_code", "a destination not kept, as a reason", [
            "destination": nil, "destination_unknown": 3,
        ]),
        check("flow", "destination_unknown_code", "reason 4", ["destination": nil, "destination_unknown": 4]),
        check("flow", "bytes_sent_range", "a negative count", merged(knownBytes, FlowRows.columns(["bytes_sent": -1]))),
        check("flow", "bytes_received_range", "a negative count", merged(
            knownBytes,
            FlowRows.columns(["bytes_received": -1])
        )),
        check("flow", "bytes_unknown_code", "reason 4", ["bytes_unknown": 4]),
        check("flow", "first_seen_is_start_flag", "a flag of 2", ["first_seen_is_start": 2]),
        check("flow", "end_exact_flag", "a flag of 2", merged(ended, FlowRows.columns(["end_exact": 2]))),
        check("flow", "end_in_gap_flag", "a flag of 2", merged(ended, FlowRows.columns(["end_in_gap": 2]))),
        check("flow", "new_for_actor_flag", "a flag of 2", ["new_for_actor": 2]),
        check("flow", "new_for_actor_unknown_code", "reason 4", ["new_for_actor": nil, "new_for_actor_unknown": 4]),
        check("flow", "new_for_mac_flag", "a flag of 2", ["new_for_mac": 2]),
        check("flow", "new_for_mac_unknown_code", "reason 4", ["new_for_mac": nil, "new_for_mac_unknown": 4]),
        check("flow", "sighted_flag", "sighted 2", ["sighted": 2]),
        check("flow", "rev_range", "revision 0", ["rev": 0]),
    ]

    static let flowFacts: [CheckCase] = [
        check("flow", "process_known_or_reason", "neither a process nor a reason", ["process": nil]),
        check("flow", "process_known_or_reason", "a process and a reason", ["process_unknown": 2]),
        check("flow", "remembered_has_session", "remembered with no session", [
            "strength": 1, "session": nil, "chain_complete": nil, "root_running": nil,
        ]),
        check("flow", "not_provisional_and_revised", "provisional and revised", ["join_flags": 17]),
        check("flow", "lost_session_has_none", "may have lost a session, with one", ["join_flags": 8]),
        check("flow", "chain_with_session", "a chain with no session", ["session": nil, "root_running": nil]),
        check("flow", "chain_with_session", "a session with no chain", ["chain_complete": nil]),
        check("flow", "root_running_with_session", "a root with no session", ["session": nil, "chain_complete": nil]),
        check("flow", "root_running_with_session", "a session with nothing said of its root", ["root_running": nil]),
        check("flow", "root_running_with_session", "a root's state and a reason", ["root_running_unknown": 2]),
        check("flow", "root_running_with_session", "a root's reason with no session", [
            "session": nil, "chain_complete": nil, "root_running": nil, "root_running_unknown": 2,
        ]),
        check("flow", "tool_unknown_when_not_known", "a tool not known with no reason", ["tool": 2]),
        check("flow", "tool_unknown_when_not_known", "the subject itself with a reason", ["tool_unknown": 1]),
        check("flow", "tool_named_has_process", "a tool named by no process", [
            "tool": 1, "process": nil, "process_unknown": 2,
        ]),
        check("flow", "local_known_or_reason", "neither a local end nor a reason", [
            "local_address": nil, "local_port": nil,
        ]),
        check("flow", "local_known_or_reason", "a zero in place of an unknown", [
            "local_address": Data([0, 0, 0, 0]), "local_port": 0, "local_unknown": 2,
        ]),
        check("flow", "local_whole", "an address with no port", ["local_port": nil]),
        check("flow", "local_whole", "a port with no address", ["local_address": nil, "local_unknown": 2]),
        check("flow", "remote_known_or_reason", "neither a far end nor a reason", [
            "remote_address": nil, "remote_port": nil,
        ]),
        check("flow", "remote_known_or_reason", "a zero in place of an unknown", [
            "remote_address": Data([0, 0, 0, 0]), "remote_port": 0, "remote_unknown": 2,
        ]),
        check("flow", "remote_whole", "an address with no port", ["remote_port": nil]),
        check("flow", "remote_whole", "a port with no address", ["remote_address": nil, "remote_unknown": 2]),
        check("flow", "direction_known_or_reason", "neither a direction nor a reason", ["direction": nil]),
        check("flow", "direction_known_or_reason", "a direction and a reason", ["direction_unknown": 2]),
        check("flow", "host_known_or_reason", "neither a host nor a reason", ["host_unknown": nil]),
        check("flow", "host_known_or_reason", "a host and a reason", merged(
            knownHost,
            FlowRows.columns(["host_unknown": 1])
        )),
        check("flow", "host_whole", "a host with no source", ["host": "api.example.com", "host_unknown": nil]),
        check("flow", "host_whole", "a source with no host", ["host_source": 0]),
        check("flow", "host_truncated_with_host", "no host, marked as cut", ["host_truncated": 1]),
        check("flow", "destination_known_or_reason", "neither a destination nor a reason", ["destination": nil]),
        check("flow", "destination_known_or_reason", "a destination and a reason", ["destination_unknown": 1]),
        check("flow", "bytes_known_or_reason", "a zero in place of an unknown", ["bytes_sent": 0, "bytes_received": 0]),
        check("flow", "bytes_known_or_reason", "neither counts nor a reason", ["bytes_unknown": nil]),
        check("flow", "bytes_whole", "bytes sent with no bytes received", ["bytes_sent": 100, "bytes_unknown": nil]),
        check("flow", "bytes_whole", "bytes received with no bytes sent", ["bytes_received": 200]),
        check("flow", "last_seen_after_first", "last seen before first seen", ["last_seen": start + 4]),
        check("flow", "end_after_last_seen", "an end before the last sighting", [
            "end_time": start + 109, "end_exact": 0, "end_in_gap": 0,
        ]),
        check("flow", "end_whole", "an end with no exactness", ["end_time": start + 115, "end_in_gap": 0]),
        check("flow", "end_whole", "an end with no word on a gap", ["end_time": start + 115, "end_exact": 0]),
        check("flow", "end_whole", "exactness with no end", ["end_exact": 0]),
        check("flow", "end_whole", "a word on a gap with no end", ["end_in_gap": 0]),
        check("flow", "end_in_gap_inexact_without_bytes", "an exact end inside a gap", merged(
            ended,
            FlowRows.columns(["end_exact": 1, "end_in_gap": 1])
        )),
        check("flow", "end_in_gap_inexact_without_bytes", "bytes with an end inside a gap", merged(
            ended,
            knownBytes,
            FlowRows.columns(["end_in_gap": 1])
        )),
        check("flow", "end_in_gap_bytes_reason", "an end inside a gap, its counts not kept", merged(
            ended,
            FlowRows.columns(["end_in_gap": 1, "bytes_unknown": 3])
        )),
        check("flow", "new_for_actor_known_or_reason", "neither an answer nor a reason", ["new_for_actor": nil]),
        check("flow", "new_for_actor_known_or_reason", "an answer and a reason", ["new_for_actor_unknown": 2]),
        check("flow", "new_for_mac_known_or_reason", "neither an answer nor a reason", ["new_for_mac": nil]),
        check("flow", "new_for_mac_known_or_reason", "an answer and a reason", ["new_for_mac_unknown": 1]),
        check("flow", "new_for_mac_is_new_for_actor", "new for the Mac, not for the actor", ["new_for_actor": 0]),
    ]

    static let farEnd: [CheckCase] = [
        check("flow", "far_end_not_kept_whole", "a far end not kept, its host not covered", merged(
            farEndNotKept,
            FlowRows.columns(["host_unknown": 1])
        )),
        check("flow", "far_end_not_kept_whole", "a far end not kept, its host kept", merged(
            farEndNotKept,
            knownHost
        )),
        check("flow", "far_end_not_kept_whole", "a far end kept, its host not kept", ["host_unknown": 3]),
        check("flow", "far_end_not_kept_whole", "a far end not kept, its local end kept", merged(
            farEndNotKept,
            FlowRows.columns(["local_address": Data([192, 0, 2, 10]), "local_port": 50000, "local_unknown": nil])
        )),
        check("flow", "far_end_not_kept_whole", "a far end kept, its local end not kept", [
            "local_address": nil, "local_port": nil, "local_unknown": 3,
        ]),
        check("flow", "far_end_not_kept_whole", "a far end not kept, first contact not reported", merged(
            farEndNotKept,
            firstContactUnknown(2)
        )),
        check("flow", "far_end_not_kept_whole", "a far end not kept, first contact not covered", merged(
            farEndNotKept,
            firstContactUnknown(1)
        )),
        check("flow", "far_end_not_kept_whole", "a far end not kept, new for the actor", merged(
            farEndNotKept,
            FlowRows.columns(["new_for_actor": 1, "new_for_actor_unknown": nil])
        )),
        check("flow", "far_end_not_kept_whole", "a far end not kept, not new for the Mac", merged(
            farEndNotKept,
            FlowRows.columns(["new_for_mac": 0, "new_for_mac_unknown": nil])
        )),
        check("flow", "far_end_not_kept_whole", "a far end not kept, this Mac's first contact not reported", merged(
            farEndNotKept,
            FlowRows.columns(["new_for_mac_unknown": 2])
        )),
        check("flow", "far_end_not_kept_whole", "a far end kept, first contact not kept", firstContactUnknown(3)),
        check("flow", "far_end_not_kept_has_destination", "a far end not kept, its destination not known", merged(
            farEndNotKept,
            FlowRows.columns(["destination": nil, "destination_unknown": 2])
        )),
    ]

    static let gap: [CheckCase] = [
        check("flow_gap", "source_code", "a source with no code", ["source": 3]),
        check("flow_gap", "stream_code", "a stream with no code", ["stream": 2]),
        check("flow_gap", "reason_code", "reason 16", ["reason": 16]),
        check("flow_gap", "reason_code", "a negative reason", ["reason": -1]),
        check("flow_gap", "reason_code", "a reason that is not a whole number", ["reason": 2.5]),
        check("flow_gap", "finish_after_start", "a finish before the start", ["finish": start + 199]),
    ]

    /// Checks of one count on `flow_coverage`, with its reason and its highest value in the minute.
    static func countChecks(_ name: String) -> [CheckCase] {
        let unknown = name + "_unknown"
        let highest = name + "_max"
        return [
            check("flow_coverage", name + "_range", "a negative count", [name: (-1).databaseValue]),
            check("flow_coverage", unknown + "_code", "reason 4", [
                name: .null, highest: .null, unknown: 4.databaseValue,
            ]),
            check("flow_coverage", highest + "_range", "a negative highest count", [
                name: .null, unknown: 2.databaseValue, highest: (-1).databaseValue,
            ]),
            check("flow_coverage", name + "_known_or_reason", "neither a count nor a reason", [name: .null]),
            check("flow_coverage", name + "_known_or_reason", "a zero in place of an unknown", [
                unknown: 2.databaseValue,
            ]),
            check("flow_coverage", highest + "_covers", "a count above the minute's highest", [name: 3.databaseValue]),
            check("flow_coverage", highest + "_covers", "a count with no highest", [highest: .null]),
        ]
    }

    static var coverage: [CheckCase] {
        [
            check("flow_coverage", "minute_whole", "a minute off its start", ["minute": FlowRows.minute + 61]),
            check("flow_coverage", "minute_whole", "a minute that is not a whole number", [
                "minute": Double(FlowRows.minute + 60) + 0.5,
            ]),
            check("flow_coverage", "interval_positive", "an interval of zero", ["interval_ms": 0]),
            check("flow_coverage", "state_code", "a state with no code", ["state": 3]),
            check("flow_coverage", "processes_over_limit_range", "a negative count", ["processes_over_limit": -1]),
            check("flow_coverage", "processes_over_limit_unknown_code", "reason 4", [
                "processes_over_limit": nil, "processes_over_limit_unknown": 4,
            ]),
            check("flow_coverage", "processes_over_limit_known_or_reason", "neither a count nor a reason", [
                "processes_over_limit": nil,
            ]),
            check("flow_coverage", "processes_over_limit_known_or_reason", "a zero in place of an unknown", [
                "processes_over_limit_unknown": 2,
            ]),
        ] + countChecks("unreadable") + countChecks("over_limit")
    }
}
