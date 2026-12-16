// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The destinations of the day as B9's card draws them: the rows in the order they are given, in groups (views.md
/// §15).
///
/// The order is the ledger's, made upstream (the knowledge base's categories in the guide's order, "This Mac",
/// "Browsers", then "Unrecognized"; each group by its own rule): the view puts nothing in another order. A group is a
/// run of rows of one kind. Its name and symbol stand on its first row and a hairline above it separates it from the
/// group before (B9: `.nr.top`); a kind that comes again after another starts a group again, so a ledger given out of
/// order is drawn as given.
///
/// A row whose identity an earlier row already has is left out, so no identity is drawn twice, and `omitted` counts
/// them.
///
/// An empty ledger is never handed to the view in place of the empty state: it draws its header alone. A view that has
/// no destination to show is the next pieces' to say ("Nothing yet.", F4), with the gap and coverage lines.
public struct NetworkLedger: Sendable, Hashable {
    /// A row with its place and whether it starts a group.
    struct Entry: Identifiable {
        let row: NetworkRow
        /// The row's place in the ledger, from 0.
        let place: Int
        /// Whether the row is the first of its group, so that it names the group.
        let startsGroup: Bool

        var id: NetworkRow.Identity {
            row.id
        }

        /// Whether a hairline stands above the row: it starts a group that is not the first.
        var hasRuleAbove: Bool {
            startsGroup && place > 0
        }
    }

    /// The rows, in the order drawn.
    public let rows: [NetworkRow]

    /// How many of the rows given were left out because an earlier row had their identity. A value, so that a later
    /// piece can test it and log it (a count, never a name): nothing is dropped silently.
    public let omitted: Int

    /// Makes a ledger from rows in the order to draw them.
    public init(rows: [NetworkRow]) {
        var seen = Set<NetworkRow.Identity>()
        let kept = rows.filter { seen.insert($0.id).inserted }
        self.rows = kept
        omitted = rows.count - kept.count
    }

    /// The rows with their places and group starts.
    var entries: [Entry] {
        rows.enumerated().map { place, row in
            Entry(row: row, place: place, startsGroup: place == 0 || rows[place - 1].group.kind != row.group.kind)
        }
    }
}
