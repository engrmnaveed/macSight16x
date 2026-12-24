// SPDX-License-Identifier: Apache-2.0

import GRDB

/// The CHECKs `flows-2` adds to a session: those of the program it was recognized by.
extension FlowCheckCases {
    /// A program whose signature is not known: every column of the fact is NULL.
    static func rootSigning(_ changes: KeyValuePairs<String, (any DatabaseValueConvertible)?> = [:]) -> Columns {
        FlowRows.columns([
            "root_signing_id": nil, "root_team_id": nil, "root_platform": nil, "root_ad_hoc": nil,
            "root_validity": nil,
        ]).merging(FlowRows.columns(changes)) { $1 }
    }

    static let rootProgram: [CheckCase] = [
        check("session", "root_path_truncated_flag", "a flag of 2", ["root_path_truncated": 2]),
        check("session", "root_path_truncated_with_path", "no path, marked as cut", [
            "root_path": nil, "root_path_unknown": 3, "root_path_truncated": 1,
        ]),
        check("session", "root_path_unknown_code", "reason 4", ["root_path": nil, "root_path_unknown": 4]),
        check("session", "root_path_known_or_reason", "neither a path nor a reason", ["root_path": nil]),
        check("session", "root_path_known_or_reason", "a path and a reason", ["root_path_unknown": 3]),
        check("session", "root_signing_id_truncated_flag", "a flag of 2", ["root_signing_id_truncated": 2]),
        check("session", "root_signing_id_truncated_with_id", "no identifier, marked as cut", rootSigning([
            "root_signing_unknown": 1, "root_signing_id_truncated": 1,
        ])),
        check("session", "root_team_id_truncated_flag", "a flag of 2", ["root_team_id_truncated": 2]),
        check("session", "root_team_id_truncated_with_id", "no team, marked as cut", [
            "root_team_id": nil, "root_team_id_truncated": 1,
        ]),
        check("session", "root_platform_flag", "a flag of 2", ["root_platform": 2]),
        check("session", "root_ad_hoc_flag", "a flag of 2", ["root_ad_hoc": 2]),
        check("session", "root_validity_code", "a validity with no code", ["root_validity": 4]),
        check("session", "root_signing_whole", "a signature with no platform flag", ["root_platform": nil]),
        check("session", "root_signing_whole", "a signature with no ad hoc flag", ["root_ad_hoc": nil]),
        check("session", "root_signing_whole", "a signature with no validity", ["root_validity": nil]),
        check("session", "root_signing_whole", "a validity with no signature", rootSigning([
            "root_signing_unknown": 1, "root_validity": 0,
        ])),
        check("session", "root_signing_whole", "a team with no signature", rootSigning([
            "root_signing_unknown": 1, "root_team_id": "EXAMPLETEAM",
        ])),
        check("session", "root_signing_whole", "a platform flag with no signature", rootSigning([
            "root_signing_unknown": 1, "root_platform": 0,
        ])),
        check("session", "root_signing_whole", "an ad hoc flag with no signature", rootSigning([
            "root_signing_unknown": 1, "root_ad_hoc": 0,
        ])),
        check("session", "root_signing_unknown_code", "reason 4", rootSigning(["root_signing_unknown": 4])),
        check("session", "root_signing_known_or_reason", "neither a signature nor a reason", rootSigning()),
        check("session", "root_signing_known_or_reason", "a signature and a reason", ["root_signing_unknown": 2]),
    ]
}
