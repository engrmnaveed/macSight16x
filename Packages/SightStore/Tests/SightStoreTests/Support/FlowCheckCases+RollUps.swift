// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB

extension FlowCheckCases {
    /// Three connections first seen in the bucket: one with an exact start, one ended, none with known counts.
    static let threeConnections = FlowRows.columns([
        "connections": 3, "exact_starts": 1, "ended": 1, "bytes_known": 0, "bytes_unknown": 3,
    ])

    /// One connection, its counts known.
    static let countedBytes = FlowRows.columns([
        "bytes_sent": 100, "bytes_received": 200, "bytes_known": 1, "bytes_unknown": 0,
    ])

    /// The checks a minute and an hour roll-up share.
    static func sharedChecks(_ table: String) -> [CheckCase] {
        [
            check(table, "source_code", "a source with no code", ["source": 3]),
            check(table, "connections_range", "no connection", ["connections": 0, "bytes_unknown": 0]),
            check(table, "exact_starts_range", "more exact starts than connections", merged(
                threeConnections,
                FlowRows.columns(["exact_starts": 4])
            )),
            check(table, "exact_starts_range", "a negative count", ["exact_starts": -1]),
            check(table, "ended_range", "more ended than connections", merged(
                threeConnections,
                FlowRows.columns(["ended": 4])
            )),
            check(table, "ended_range", "a negative count", ["ended": -1]),
            check(table, "bytes_sent_range", "a negative count", merged(
                countedBytes,
                FlowRows.columns(["bytes_sent": -1])
            )),
            check(table, "bytes_received_range", "a negative count", merged(
                countedBytes,
                FlowRows.columns(["bytes_received": -1])
            )),
            check(table, "bytes_known_range", "a negative count", ["bytes_known": -1, "bytes_unknown": 2]),
            check(table, "bytes_unknown_range", "a negative count", merged(threeConnections, FlowRows.columns([
                "bytes_known": 4, "bytes_unknown": -1, "bytes_sent": 1, "bytes_received": 1,
            ]))),
            check(table, "bytes_when_known", "a zero in place of an unknown", ["bytes_sent": 0, "bytes_received": 0]),
            check(table, "bytes_when_known", "counts known with no bytes", merged(
                countedBytes,
                FlowRows.columns(["bytes_sent": nil, "bytes_received": nil])
            )),
            check(table, "bytes_whole", "bytes sent with no bytes received", merged(
                countedBytes,
                FlowRows.columns(["bytes_received": nil])
            )),
            check(table, "bytes_whole", "bytes received with no bytes sent", ["bytes_received": 200]),
            check(table, "bytes_counted", "fewer connections counted than there were", merged(
                threeConnections,
                FlowRows.columns(["bytes_unknown": 2])
            )),
            check(table, "bytes_counted", "more connections counted than there were", merged(
                threeConnections,
                FlowRows.columns(["bytes_unknown": 4])
            )),
        ]
    }

    static var rollUps: [CheckCase] {
        [
            check("flow_minute", "minute_whole", "a minute off its start", ["minute": FlowRows.minute + 61]),
            check("flow_hour", "hour_whole", "an hour off its start", ["hour": FlowRows.hour + 3601]),
            check("flow_hour", "hour_whole", "a whole minute that is not a whole hour", ["hour": FlowRows.hour + 60]),
            check("flow_hour", "class_code", "a class past the room left", ["class": 16, "service_key": nil]),
            check("flow_hour", "class_code", "a negative class", ["class": -1, "service_key": nil]),
            check("flow_hour", "service_key_shape", "a capital letter", ["service_key": "Example-code-host"]),
            check("flow_hour", "service_key_shape", "an empty key", ["service_key": ""]),
            check("flow_hour", "service_key_shape", "a key of 65 bytes", [
                "service_key": String(repeating: "a", count: 65),
            ]),
            check("flow_hour", "service_key_shape", "a semicolon", ["service_key": "a;b"]),
            check("flow_hour", "service_key_shape", "a letter outside a to z", ["service_key": "dr\u{F6}m"]),
            check("flow_hour", "service_key_shape", "a host name", ["service_key": "api.example.com"]),
            check("flow_hour", "service_key_for_service", "a service with no key", ["service_key": nil]),
            check("flow_hour", "service_key_for_service", "an unrecognized destination with a key", ["class": 0]),
            check("flow_hour", "service_key_for_service", "this Mac with a key", ["class": 1]),
            check("flow_hour", "service_key_for_service", "a destination not kept, with a key", ["class": 3]),
            check("flow_hour", "service_key_for_service", "a destination not known, with a key", ["class": 4]),
            check("flow_hour", "service_key_for_service", "a reserved class, with a key", ["class": 15]),
        ] + sharedChecks("flow_minute") + sharedChecks("flow_hour")
    }

    static let progress: [CheckCase] = [
        check("flow_progress", "one_row", "a second row", ["id": 2]),
        check("flow_progress", "next_rev_range", "revision 0 next", ["next_rev": 0, "rolled_through_rev": nil]),
        check("flow_progress", "rolled_before_next", "rolled through a revision not given yet", [
            "rolled_through_rev": 2,
        ]),
        check("flow_progress", "rolled_before_next", "a negative revision", ["rolled_through_rev": -1]),
    ]
}
