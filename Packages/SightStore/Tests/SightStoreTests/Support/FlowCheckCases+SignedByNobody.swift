// SPDX-License-Identifier: Apache-2.0

import GRDB

extension FlowRows {
    /// What a process's row says of a program that was read and that nobody signed (`flows-3`).
    static let signedByNobody = FlowCheckCases.signing(["signing_unknown": 2, "signing_none": 1])

    /// A whole row of such a process, beside those of the graph and the fresh one.
    static let processSignedByNobody = fresh("process", columns(["id": 11, "pid": 5001]))
        .merging(signedByNobody) { $1 }

    /// The same on a session's row, of the program it was recognized by.
    static let rootSignedByNobody = FlowCheckCases.rootSigning(["root_signing_unknown": 2, "root_signing_none": 1])
}

/// The CHECKs `flows-3` adds: that nobody signed a program stands with no identifier and with the one reason, that none
/// was given.
extension FlowCheckCases {
    static let signedByNobody: [CheckCase] = [
        check("process", "signing_none_flag", "a flag of 2", signing(["signing_unknown": 2, "signing_none": 2])),
        check("process", "signing_none_without_id", "nobody, beside an identifier", ["signing_none": 1]),
        check("process", "signing_none_without_id", "nobody, beside an identifier and the reason", [
            "signing_unknown": 2, "signing_none": 1,
        ]),
        check("process", "signing_none_without_id", "nobody, and no reason", signing(["signing_none": 1])),
        check("process", "signing_none_without_id", "nobody, where no signature can be given", signing([
            "signing_unknown": 1, "signing_none": 1,
        ])),
        check("process", "signing_none_without_id", "nobody, where one was not kept", signing([
            "signing_unknown": 3, "signing_none": 1,
        ])),
        check("session", "root_signing_none_flag", "a flag of 2", rootSigning([
            "root_signing_unknown": 2, "root_signing_none": 2,
        ])),
        // An identifier beside the reason, and neither of them, break the rule of `flows-2`, which comes first.
        check("session", "root_signing_none_without_id", "nobody, beside an identifier", ["root_signing_none": 1]),
        check("session", "root_signing_none_without_id", "nobody, where no signature can be given", rootSigning([
            "root_signing_unknown": 1, "root_signing_none": 1,
        ])),
        check("session", "root_signing_none_without_id", "nobody, where one was not kept", rootSigning([
            "root_signing_unknown": 3, "root_signing_none": 1,
        ])),
    ]
}
