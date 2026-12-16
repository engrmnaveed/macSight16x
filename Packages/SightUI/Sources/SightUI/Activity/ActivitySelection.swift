// SPDX-License-Identifier: Apache-2.0

import Foundation

/// How the 4× table's selection moves (B4; views.md §13.11; the lead's ruling D14), as pure rules the view applies.
///
/// One row is selected at a time, held by its identity (`ActivityTableRow.id`, its burst's), so it survives a sort, a
/// chip and the minute tick, which make the rows again under the same identities; it clears when its row is no longer
/// shown (`ActivityTimeline.selected(_:filter:)`). A gap's row has no identity a selection can hold, so it is never
/// selected, and Up and Down pass over it.
enum ActivitySelection {
    /// A key that moves the selection.
    enum Step: Sendable, Hashable {
        /// Up: the row drawn above.
        case previous
        /// Down: the row drawn below.
        case next
    }

    /// What Escape leaves, and whether it did anything, so the key is left to whatever else would take it otherwise.
    struct Escape: Sendable, Hashable {
        let selection: ActivityLine.Identity?
        let handled: Bool
    }

    /// What to bring into view after a key moved the selection.
    enum Reveal: Sendable, Hashable {
        /// The top of the table, where its header is.
        case top
        /// An entry of the table, wholly, scrolling no more than it needs.
        case entry(ActivityTableEntry.Key)
    }

    /// The selection after a click on a row: that row, or none when it was the one selected.
    static func clicking(
        _ row: ActivityLine.Identity,
        from selection: ActivityLine.Identity?
    ) -> ActivityLine.Identity? {
        row == selection ? nil : row
    }

    /// The selection after Up or Down, in `drawn`, the rows in the order drawn: the row above or below the one
    /// selected; with none selected, or one that is not drawn, the first row drawn for Down and the last for Up; at an
    /// end, the same row. `nil` only when no row is drawn.
    static func moving(
        _ step: Step,
        from selection: ActivityLine.Identity?,
        in drawn: [ActivityLine.Identity]
    ) -> ActivityLine.Identity? {
        guard let selection, let place = drawn.firstIndex(of: selection) else {
            return step == .next ? drawn.first : drawn.last
        }
        switch step {
        case .previous: return drawn[max(drawn.startIndex, place - 1)]
        case .next: return drawn[min(drawn.endIndex - 1, place + 1)]
        }
    }

    /// The selection after Escape: none, handled only when there was one.
    static func escaping(_ selection: ActivityLine.Identity?) -> Escape {
        Escape(selection: nil, handled: selection != nil)
    }

    /// The rows of the table's entries, in the order drawn, which Up and Down follow: every row and no gap.
    static func drawn(_ entries: [ActivityTableEntry]) -> [ActivityLine.Identity] {
        entries.compactMap { $0.row?.id }
    }

    /// What to bring into view after `step` selected `selection` among `entries`, the keys of the table's entries in
    /// the order drawn: for Down (`next`) the row itself, which scrolling no more than it needs leaves at the bottom;
    /// for Up (`previous`) the entry above it, a gap's row included, so that the row stands below the header that
    /// sticks at the top; for the first entry, the top of the table. `nil` when nothing selected is drawn.
    static func revealing(
        _ step: Step,
        _ selection: ActivityLine.Identity?,
        in entries: [ActivityTableEntry.Key]
    ) -> Reveal? {
        guard let selection, let place = entries.firstIndex(of: .row(selection)) else { return nil }
        switch step {
        case .next: return .entry(entries[place])
        case .previous: return place == entries.startIndex ? .top : .entry(entries[place - 1])
        }
    }
}

extension ActivityTimeline {
    /// The row a selection holds while it is shown: in this timeline's rows and kept by the chip in force; otherwise
    /// `nil`, and the selection is cleared (views.md §13.11).
    func selected(_ selection: ActivityLine.Identity?, filter: ActivityFilter) -> ActivityTableRow? {
        guard let selection else { return nil }
        let shown = filter.inForce(counts)
        return rows.first { $0.id == selection && shown.includes($0.notice) }
    }
}
