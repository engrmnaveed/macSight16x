// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Who a session talked to, as B7's "Talked to" card draws it (views.md §14.8): one row a destination in the order
/// given, grouped by category, with the calm rows folded into one line until the person asks for them.
///
/// The order, the grouping and which rows fold are the maker's. This type keeps two things true whatever it is given:
/// no identity is drawn twice, and a row that is new, held, stopped or not kept is never out of sight.
public struct AgentSessionLedger: Sendable, Hashable {
    /// What the card is of, which is its title. Sight sees talk only where a source says what a connection carried.
    public enum Title: Sendable, Hashable, CaseIterable {
        /// "Talked to" (B7).
        case talkedTo
        /// "Connected to", on a day whose sources only see that a connection is open.
        case connectedTo
    }

    /// Which columns the rows have beside the destination. A day whose sources cannot know a thing has no column for
    /// it, which would say the same in every row; one some source of which can has it, and a row without the thing says
    /// so there. So it is said of the whole ledger, and no row can differ.
    public struct Columns: Sendable, Hashable {
        /// What kind of destination it is, which needs its name.
        public let category: Bool
        /// What the policy did, its glyph and its word.
        public let status: Bool
        /// How much data moved.
        public let amount: Bool

        /// Makes the columns.
        public init(category: Bool, status: Bool, amount: Bool) {
            self.category = category
            self.status = status
            self.amount = amount
        }
    }

    /// The rows that start out of sight, and the line that stands for them.
    public struct Fold: Sendable, Hashable {
        /// Which rows.
        public let rows: Set<NetworkRow.Identity>
        /// What the line says, true of every one of them: "6 more, all in scope."
        public let words: String

        /// Makes a fold.
        public init(rows: Set<NetworkRow.Identity>, words: String) {
            self.rows = rows
            self.words = words
        }
    }

    /// What the card draws: the rows, and the line under them when some are out of sight.
    struct Shown: Equatable {
        /// The rows, in order, with their places and group starts.
        let entries: [Entry]
        /// How many rows are out of sight.
        let hidden: Int
        /// The fold's own words, where they are true of what is hidden; `nil` where the view must say it with a count.
        let words: String?
    }

    /// A row with its place and whether it starts a group.
    struct Entry: Identifiable, Equatable {
        let row: AgentSessionRow
        /// The row's place among those drawn, from 0.
        let place: Int
        /// Whether the row has a hairline above it, and names its category where there is a column for one.
        let startsGroup: Bool

        var id: NetworkRow.Identity {
            row.id
        }
    }

    /// What the card is of.
    public let title: Title

    /// The words beside the card's title: "14 services, grouped by what they are", or `nil` where there is nothing to
    /// count.
    public let caption: String?

    /// The columns every row has.
    public let columns: Columns

    /// Every row, folded or not, in the order drawn.
    public let rows: [AgentSessionRow]

    /// The rows that start out of sight, or `nil` where every row is shown.
    public let fold: Fold?

    /// Lines under the rows that say what they leave out or cannot say, or, with no row, the lines in their place: "No
    /// connections yet.", "Sight treats Example Browser as a browser, so it doesn't keep where this session connected."
    public let notes: [AgentWords]

    /// How many rows were left out because an earlier row had their identity. A value, so that a later piece can test
    /// it and log it (a count, never a name).
    public let omitted: Int

    /// Makes a ledger from every row, in the order to draw them. `notes` has no default, so that nobody makes a card
    /// without saying whether it has any: with no row and no line, an empty card would say that nothing was talked to.
    /// Nor have `title` and `columns`: one forgotten would say "Talked to" of a day only looked at, or "not known" in
    /// every row of it.
    public init(
        title: Title,
        caption: String?,
        columns: Columns,
        rows: [AgentSessionRow],
        fold: Fold? = nil,
        notes: [AgentWords]
    ) {
        var seen = Set<NetworkRow.Identity>()
        let kept = rows.filter { seen.insert($0.id).inserted }
        self.title = title
        self.caption = caption
        self.columns = columns
        self.rows = kept
        self.fold = fold
        self.notes = notes
        omitted = rows.count - kept.count
    }

    /// What is drawn before "Show all" is pressed, and after.
    ///
    /// Folded: every row that stays in sight, wherever it stands and however many there are, and of the rows the fold
    /// does not name the first that bring what is drawn to `limit`. So only calm rows are ever out of sight. The fold's
    /// words are used only where exactly its rows are; a row it named that must be shown, or a row past the limit,
    /// makes them untrue.
    func shown(all: Bool, limit: Int = AgentsPage.rowsShown) -> Shown {
        guard !all else { return Shown(entries: entries(rows), hidden: 0, words: nil) }
        let folded = fold?.rows ?? []
        let open = rows.filter { !folded.contains($0.id) || $0.staysInSight }
        var room = limit - open.count(where: \.staysInSight)
        let drawn = open.filter { row in
            guard !row.staysInSight else { return true }
            room -= 1
            return room >= 0
        }
        let hidden = rows.count - drawn.count
        let isFoldAlone = open.count == drawn.count && hidden == folded.count
        return Shown(entries: entries(drawn), hidden: hidden, words: isFoldAlone ? fold?.words : nil)
    }

    /// Rows with their places; a run of rows of one kind is a group, and all of them are one with no column that says
    /// the kind.
    private func entries(_ rows: [AgentSessionRow]) -> [Entry] {
        rows.enumerated().map { place, row in
            let isNew = columns.category && place > 0 && rows[place - 1].group.kind != row.group.kind
            return Entry(row: row, place: place, startsGroup: place == 0 || isNew)
        }
    }
}
