// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of what opens in the timeline (views.md §13.8), each a proposal: when an address under a line was seen,
/// and how much of a closed hour is still going on.
extension ActivityText {
    /// When an address was seen, from its first time to its last: "between 9:25 AM and 9:57 AM".
    static func between(_ first: String, and last: String) -> String {
        String(
            localized: "between \(first) and \(last)",
            bundle: .module,
            comment: "Beside an address under an activity line: when it was seen. The arguments are clock times."
        )
    }

    /// When an address was first seen, while a connection to it is open: "since 9:30 AM".
    static func since(_ first: String) -> String {
        String(
            localized: "since \(first)",
            bundle: .module,
            comment: "Beside an address under an activity line, connected now: when it was first seen. A clock time."
        )
    }

    /// How many lines of a closed hour tell of what is connected now, which stay in sight under it.
    static func stillConnected(_ count: String) -> String {
        String(
            localized: "\(count) still connected",
            bundle: .module,
            comment: """
            VoiceOver value of a closed hour's header in the activity timeline, after how many events it holds. The \
            argument is a formatted number of events: those whose connection is still open, read under the header.
            """
        )
    }
}
