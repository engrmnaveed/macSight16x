// SPDX-License-Identifier: Apache-2.0

import Foundation

/// F3's Very much: more agents and bots than `AgentsPage.crowdedAbove`, in compact rows grouped by what they are doing
/// ("Working 6 of 9", "Idle 22 of 31"), with the filter in force and how many it keeps ("28 of 46 agents and bots"),
/// bounded: `AgentsPage.rowsShown` rows are drawn and "Show all" draws the rest, lazily (views.md §14.4).
///
/// The filter field is drawn only when the page gives the text in force, and its clear button only when the view is
/// given a callback to clear it: there is no search to type into yet (the toolbar's field is a later piece).
public struct AgentsCrowd: Sendable, Hashable {
    /// A group of compact rows under a header that sticks while the rows scroll.
    public struct Group: Sendable, Hashable {
        /// The group's name: "Working", "Idle".
        public let title: String

        /// How many of the whole it holds: "6 of 9".
        public let count: String

        /// Its rows, in the order drawn.
        public let rows: [AgentRow]

        /// Makes a group.
        public init(title: String, count: String, rows: [AgentRow]) {
            self.title = title
            self.count = count
            self.rows = rows
        }
    }

    /// The text of the filter in force, shown in a field, or `nil` for no filter. The person's own text.
    public let filter: String?

    /// How many the filter keeps: "28 of 46 agents and bots".
    public let count: String

    /// The groups, in the order drawn. A group with no row is not drawn, and a row whose identity an earlier row has is
    /// left out.
    public let groups: [Group]

    /// One line under the card that says why what is listed may be less than there is (the lead's ruling G3), in the
    /// caller's words, or `nil`.
    public let notice: String?

    /// Whether this Mac is offline: the banner above the rest (F3).
    public let isOffline: Bool

    /// Makes the crowded page. With a filter in force and no group the page says that nothing matches, and keeps the
    /// filter and its count (the lead's ruling G1); with no filter and no group it is Empty.
    public init(
        filter: String? = nil,
        count: String,
        groups: [Group],
        notice: String? = nil,
        isOffline: Bool = false
    ) {
        var seen = Set<AgentRow.Identity>()
        self.filter = filter
        self.count = count
        self.notice = notice
        self.groups = groups.compactMap { group in
            let rows = group.rows.filter { seen.insert($0.id).inserted }
            return rows.isEmpty ? nil : Group(title: group.title, count: group.count, rows: rows)
        }
        self.isOffline = isOffline
    }

    /// How many rows the page holds in all its groups.
    public var rowCount: Int {
        groups.reduce(0) { $0 + $1.rows.count }
    }
}
