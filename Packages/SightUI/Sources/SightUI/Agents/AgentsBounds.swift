// SPDX-License-Identifier: Apache-2.0

import Foundation

/// How many rows of a long list are drawn before "Show all" (views.md §14.4): a list is bounded, and what is not
/// shown is drawn lazily when it is asked for, so ten thousand rows are never laid out at once (screen-spec §F, Very
/// much; the interface rules: "Lists are bounded").
enum AgentsBounds {
    /// What a bounded list draws.
    struct Shown: Equatable {
        /// How many rows of each group are drawn, in the groups' order.
        let counts: [Int]

        /// How many rows "Show all" would add: zero when it is not drawn.
        let hidden: Int

        /// Whether "Show all" is drawn.
        var hasMore: Bool {
            hidden > 0
        }
    }

    /// The rows drawn for groups holding `counts` rows, at most `limit` of them in all, taken from the first group
    /// on, a group's rows in order. With `showsAll` every row is drawn. A group that is closed holds no row for this
    /// rule (it is given a count of zero) and counts toward nothing.
    static func shown(counts: [Int], limit: Int = AgentsPage.rowsShown, showsAll: Bool) -> Shown {
        guard !showsAll else { return Shown(counts: counts, hidden: 0) }
        var room = max(0, limit)
        var drawn: [Int] = []
        for count in counts {
            let take = min(max(0, count), room)
            drawn.append(take)
            room -= take
        }
        let total = counts.reduce(0) { $0 + max(0, $1) }
        return Shown(counts: drawn, hidden: total - drawn.reduce(0, +))
    }
}
