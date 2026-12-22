// SPDX-License-Identifier: Apache-2.0

import Foundation

/// How the 4× table's selection moves (B4; views.md §13.11; the lead's ruling D14), as pure rules the view and the
/// window's state apply.
///
/// One row is selected at a time, held by its identity (`ActivityTableRow.id`, its burst's), so it survives a sort, a
/// chip and the minute tick, which make the rows again under the same identities; it clears when its row is no longer
/// shown (`ActivityTimeline.selected(_:filter:)`). A gap's row has no identity a selection can hold, so it is never
/// selected, and Up and Down pass over it. While a row is selected, its strip's explanation ("What is New?") may be
/// open; any change of the selection closes it, and Escape closes it before it clears the selection.
enum ActivitySelection {
    /// A key that moves the selection.
    enum Step: Sendable, Hashable {
        /// Up: the row drawn above.
        case previous
        /// Down: the row drawn below.
        case next
    }

    /// A key the table answers while it holds the keyboard's focus.
    enum Key: Sendable, Hashable {
        /// Up or Down.
        case move(Step)
        /// Escape.
        case escape
    }

    /// The row selected, if any, and whether its strip's explanation is open.
    struct State: Sendable, Hashable {
        var selection: ActivityLine.Identity?
        var isExplaining = false
    }

    /// What a key leaves, and whether it did anything, so a key that did nothing is left to whatever else would take
    /// it.
    struct Answer: Sendable, Hashable {
        let state: State
        let handled: Bool
    }

    /// What to bring into view after a key moved the selection.
    enum Reveal: Sendable, Hashable {
        /// The top of the table, where its header is.
        case top
        /// An entry of the table, wholly, scrolling no more than it needs.
        case entry(ActivityTableEntry.Key)
    }

    /// The selection after a click on a row: that row, or none when it was the one selected; the explanation closed.
    static func clicking(_ row: ActivityLine.Identity, from state: State) -> State {
        State(selection: row == state.selection ? nil : row)
    }

    /// The selection after Up or Down, in `drawn`, the rows in the order drawn: the row above or below the one
    /// selected; with none selected, or one that is not drawn, the first row drawn for Down and the last for Up; at an
    /// end, the same row. `nil` only when no row is drawn.
    static func moving(
        _ step: Step,
        from selection: ActivityLine.Identity?,
        in drawn: [ActivityLine.Identity]
    ) -> ActivityLine.Identity? {
        row(step, from: selection, in: drawn)
    }

    /// `moving(_:from:in:)` for the rows of any list, whatever identifies them.
    static func row<Row: Equatable>(_ step: Step, from selection: Row?, in drawn: [Row]) -> Row? {
        guard let selection, let place = drawn.firstIndex(of: selection) else {
            return step == .next ? drawn.first : drawn.last
        }
        switch step {
        case .previous: return drawn[max(drawn.startIndex, place - 1)]
        case .next: return drawn[min(drawn.endIndex - 1, place + 1)]
        }
    }

    /// After Escape: an open explanation closes and the selection stays; otherwise the selection clears. Handled only
    /// when there was something to close or clear (the lead's ruling F7 on this piece's review).
    static func escaping(_ state: State) -> Answer {
        if state.isExplaining {
            return Answer(state: State(selection: state.selection), handled: true)
        }
        return Answer(state: State(), handled: state.selection != nil)
    }

    /// The table's answer to a key, in `drawn`, the rows in the order drawn: Up and Down move the selection and close
    /// the explanation, and are left alone when no row is drawn; Escape as `escaping(_:)`.
    static func answering(_ key: Key, _ state: State, drawn: [ActivityLine.Identity]) -> Answer {
        switch key {
        case .escape:
            return escaping(state)
        case let .move(step):
            guard let moved = moving(step, from: state.selection, in: drawn) else {
                return Answer(state: state, handled: false)
            }
            return Answer(state: State(selection: moved), handled: true)
        }
    }

    /// The state while `shown` is the selected row as drawn, or `nil` when no change is needed: when the selected row
    /// is no longer shown, the selection is written back to none and the explanation closed, so the row does not come
    /// back selected with a chip or a page.
    static func keeping(_ state: State, shown: ActivityLine.Identity?) -> State? {
        guard shown == nil, state.selection != nil || state.isExplaining else { return nil }
        return State()
    }

    /// What the strip of the row shown offers: the explanation its "What is this?" opens, or `nil` for no row and for
    /// a row that has no question mark. It is what the table keys the closing of an open explanation on, and what the
    /// strip draws its question mark from, so that the two cannot differ: a row made again without the verdict New
    /// under the same identity offers nothing, though its identity is the same (views.md §13.12).
    static func offer(of row: ActivityTableRow?) -> ActivityExplanation? {
        row.flatMap { ActivityText.explanation($0.verdict, actor: $0.actor) }
    }

    /// The state while the explanation is open and no question mark is drawn for the row shown, or `nil` when no change
    /// is needed: the row was made again without the verdict New under the same identity, so the first Escape would
    /// close nothing visible and the explanation would open again with the next New. It closes, and the selection
    /// stays (views.md §13.12).
    static func offering(_ state: State, isOffered: Bool) -> State? {
        guard state.isExplaining, !isOffered else { return nil }
        return State(selection: state.selection)
    }

    /// The state as the table leaves the screen, or `nil` when no change is needed: an open explanation closes, so that
    /// it does not open again with the table. The selection is the window's, which clears it when it leaves Activity.
    static func leaving(_ state: State) -> State? {
        state.isExplaining ? State(selection: state.selection) : nil
    }

    /// The rows of the table's entries, in the order drawn, which Up and Down follow: every row and no gap.
    static func drawn(_ entries: [ActivityTableEntry]) -> [ActivityLine.Identity] {
        entries.compactMap { $0.row?.id }
    }

    /// What to bring into view, in order, after a key selected `selection` among `entries`, the keys of the table's
    /// entries in the order drawn, wherever the table was scrolled to: first the row itself, which scrolling no more
    /// than it needs brings wholly into the view, at its bottom if it was below and at its top if it was above; then
    /// the entry above it, a gap's row included, or for the first entry the top of the table, so that a row brought to
    /// the top stands below the header that sticks there (the lead's ruling F2). Empty when nothing selected is drawn.
    static func revealing(_ selection: ActivityLine.Identity?, in entries: [ActivityTableEntry.Key]) -> [Reveal] {
        guard let selection, let place = entries.firstIndex(of: .row(selection)) else { return [] }
        let above: Reveal = place == entries.startIndex ? .top : .entry(entries[place - 1])
        return [.entry(entries[place]), above]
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

    /// The rows the keys move through, in the order the table draws them under `filter` and `sort` at a width that
    /// shows the amounts or not: the order in force (`ActivitySort.inForce`), the chip's rows only, no gap.
    func keyOrder(_ filter: ActivityFilter, sort: ActivitySort, showsAmounts: Bool) -> [ActivityLine.Identity] {
        ActivitySelection.drawn(tableEntries(filter, sort: sort.inForce(showsAmounts: showsAmounts)))
    }
}
