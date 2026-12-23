// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The sizes of the connections list and the connection inspector that are not tokens, each with the frame it comes
/// from (B10; views.md §15.8), and what follows from them. The rest are tokens.
enum ConnectionsLayout {
    // MARK: The pane beside the list

    /// The inspector's pane (B10: `aside`, 640 px), its 1 pt leading border included.
    static let paneWidth: CGFloat = 640

    /// Inside the pane (B10: `padding: 12px 20px 8px`).
    static let paneInsets = EdgeInsets(
        top: SightSpacing.space3,
        leading: SightSpacing.space5,
        bottom: SightSpacing.space2,
        trailing: SightSpacing.space5
    )

    /// Between the path, the summary and the facts (B10: `gap: 12px`).
    static let paneGap = SightSpacing.space3

    /// Around the list (B10: `padding: 20px 12px 20px 24px`).
    static let listInsets = EdgeInsets(
        top: SightSpacing.space5,
        leading: SightSpacing.space6,
        bottom: SightSpacing.space5,
        trailing: SightSpacing.space3
    )

    /// Between the heading, the card and the caption (B10: `gap: 12px`).
    static let listGap = SightSpacing.space3

    // MARK: The list (B10: `.tr`, `grid-template-columns: 56px minmax(0, 1fr) 16px`)

    /// The Time column: the activity table's 76, where the frame has 56 for "09:40:07" in a 24-hour clock. The widest
    /// clock time with seconds the formatter gives in US English, "10:00:00 PM", is 75 in `data-small`.
    static let timeColumn = ActivityLayout.timeColumn

    /// The least the Remote host column keeps beside the pane: 124, which holds "files.drop.example" (123 in
    /// `data-small`) on one line (`ConnectionsGeometryTests`). B10 is drawn at one width; a proposal.
    static let hostMinimum: CGFloat = 124

    /// The verdict glyph's column (`.tr`: 16 px).
    static let glyphColumn: CGFloat = 16

    /// Between the columns (`.tr`: `column-gap: 8px`).
    static let cellGap = SightSpacing.space2

    /// A row's padding at each side (`.tr`: `padding: 0 8px`).
    static let rowSide = SightSpacing.space2

    /// A row's height, at least, and the header's (`.tr`: 28 px).
    static let rowHeight = SightSize.sizeRowCompact

    /// What a row keeps above and below a host that takes more than one line, as B9's rows do.
    static let rowPadding = NetworkLayout.rowPadding

    /// The verdict's glyph: the status glyph of B9's rows, whose 12 px box the frames share (`.g`).
    static let rowGlyph = NetworkLayout.statusGlyph

    /// A chip's height (`.chip`: 20 px).
    static let chipHeight = ActivityLayout.chipHeight

    /// A chip's glyph (`.chip>.g`: 10 px).
    static let chipGlyph = ActivityLayout.chipGlyph

    // MARK: A window too narrow for both (the lead's ruling Q14; a proposal)

    /// The list as one column, the time with the verdict's glyph beside it, and its insets: 152.
    static var narrowListWidth: CGFloat {
        listInsets.leading + rowSide + timeColumn + cellGap + glyphColumn + rowSide + listInsets.trailing
    }

    /// The narrowest content that holds the pane beside a list with its host column: 924.
    static var wideWidth: CGFloat {
        narrowListWidth + cellGap + hostMinimum + paneWidth
    }

    /// Whether the list beside an open pane is one column, in a content area `width` wide.
    static func isNarrow(width: CGFloat) -> Bool {
        width < wideWidth
    }

    /// The pane's width in a content area `width` wide: its own beside a list that keeps its host, and what the one
    /// column leaves in a narrower one.
    static func paneWidth(content width: CGFloat) -> CGFloat {
        isNarrow(width: width) ? max(0, width - narrowListWidth) : paneWidth
    }

    // MARK: The path diagram

    /// A node, at least this high, and the verdict's part of the line (B10: `min-height: 40px`, `height: 40px`).
    static let nodeHeight: CGFloat = 40

    /// Inside a node (B10: `padding: 4px 8px`).
    static let nodeInsets = EdgeInsets(
        top: SightSpacing.space1,
        leading: SightSpacing.space2,
        bottom: SightSpacing.space1,
        trailing: SightSpacing.space2
    )

    /// Between the actor's tile and its name (B10: `gap: 6px`).
    static let tileGap = ActivityLayout.actorGap

    /// The least a line between two nodes is long (B10: `min-width: 12px`).
    static let lineMinimum = SightSpacing.space3

    /// The verdict's part of the line, at least (B10: 86 px). A longer word than the frame's "Stopped" widens it.
    static let verdictWidth: CGFloat = 86

    /// Above the verdict's word (B10: `top: 3px`), which stands over the line.
    static let verdictTop: CGFloat = 3

    /// The verdict's glyph (B10: `--z: 10px`).
    static let verdictGlyph: CGFloat = 10

    /// The least the nodes before the address keep so that it stays on one line: 80. It leaves the widest IPv4 address
    /// and port ("255.255.255.255:65535", 160) whole beside B10's actor and program in the smallest window. A
    /// proposal.
    static let nodeMinimum: CGFloat = 80

    /// The widths of the diagram's nodes, the address last, and of each plain line between them, in `width`, where the
    /// nodes would be `ideal` wide on one line and the verdict's part takes `verdict`.
    ///
    /// Where everything fits, each node has its own width and the lines share the rest, as the frame's do. Where it
    /// does not, the lines keep their least length and the nodes before the address give way first, since an address
    /// broken inside its port reads as another port ("…:44" over "3"). Where that would leave one of them less than
    /// `nodeMinimum`, as beside an IPv6 address, the address gives way with them.
    static func path(
        width: CGFloat,
        ideal: [CGFloat],
        lines: Int,
        verdict: CGFloat
    ) -> (nodes: [CGFloat], line: CGFloat) {
        let count = CGFloat(max(1, lines))
        let room = max(0, width - verdict - CGFloat(lines) * lineMinimum)
        let needed = ideal.reduce(0, +)
        guard needed > room else { return (ideal, lineMinimum + (room - needed) / count) }
        let before = Array(ideal.dropLast()), address = ideal.last ?? 0
        let given = shared(max(0, room - address), among: before)
        if zip(given, before).allSatisfy({ $0 >= min($1, nodeMinimum) }) {
            return (given + [address], lineMinimum)
        }
        return (shared(room, among: ideal), lineMinimum)
    }

    /// The widths of nodes that would be `ideal` wide and have `room` together: the widest give way first, each its own
    /// width up to one that is the same for all that are cut down to it, and its words wrap inside.
    private static func shared(_ room: CGFloat, among ideal: [CGFloat]) -> [CGFloat] {
        var left = room
        var widths = ideal
        let ascending = ideal.indices.sorted { ideal[$0] < ideal[$1] }
        for (place, index) in ascending.enumerated() {
            let share = left / CGFloat(ideal.count - place)
            widths[index] = min(ideal[index], share)
            left -= widths[index]
        }
        return widths
    }

    // MARK: The facts (B10: `.kv`, `.q`)

    /// Between the two columns of facts (B10: `column-gap: 24px`).
    static let columnGap = SightSpacing.space6

    /// The labels' column (`.kv`: 112 px).
    static let labelColumn: CGFloat = 112

    /// Between a label and its value (`.kv`: `column-gap: 8px`).
    static let labelGap = SightSpacing.space2

    /// Between a label and its "?" (`.kv>.k`: `gap: 4px`).
    static let questionGap = SightSpacing.space1

    /// Above and below a fact (`.kv`: `padding: 2px 0`), under a heading, and above the parent chain's first line.
    static let factPadding = SightSpacing.space0_5

    /// Above and below a line of a fact in `caption`, a label or Name from, which makes its line as high as a value's
    /// in `body` with the words in the middle of it (`.kv>.k`: `line-height: 18px`).
    static let captionPadding = (TypeStyle.body.lineHeight - TypeStyle.caption.lineHeight) / 2

    /// The "?" itself (`.q`: 16 px); its target is `size-hit` (screen-spec B10).
    static let question = ActivityLayout.question

    /// The question mark in it (`.q`: `font-size: 10px`).
    static let questionGlyph = ActivityLayout.questionGlyph

    /// Between a value and the mark beside it (B10: `gap: 6px`).
    static let markGap = ActivityLayout.fieldGap

    /// The dashed circle before "Unrecognized" (`.g`: 12 px).
    static let unrecognizedGlyph: CGFloat = 12

    /// Inside the box an open "?" shows its answer in (B10: `padding: 6px 8px`).
    static let answerInsets = EdgeInsets(
        top: answerPadding,
        leading: SightSpacing.space2,
        bottom: answerPadding,
        trailing: SightSpacing.space2
    )

    /// Above and below the answer in its box (B10: 6 px).
    private static let answerPadding: CGFloat = 6
}
