// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Sizes of the System overview that the frame B16 and F7 fix and no token holds, each with its source, and the rules
/// that put panels and the table in a grid.
///
/// Everything else is a design-system token. A size only the frames' CSS had, off the spacing scale, was snapped to
/// the scale; each such difference is listed in `docs/engineering/views.md` §6 and in the hand-back of the pull
/// request that built this.
enum SystemLayout {
    // MARK: Panels (`.pnl`, `.pnh`)

    /// A panel's padding across (`.pnl`: 12 px, `space-3`).
    static let panelPaddingAcross = SightSpacing.space3

    /// A panel's padding above and below (`.pnl`: 10 px, off the scale: `space-2`).
    static let panelPaddingDown = SightSpacing.space2

    /// Between a panel's header, chart and list (`.pnl`: `gap: 6px`, off the scale: `space-2`).
    static let panelGap = SightSpacing.space2

    /// A panel's header (`.pnh`: 26 px).
    static let headerHeight: CGFloat = 26

    /// Between the parts of a panel's header (`.pnh`: `gap: 8px`, `space-2`).
    static let headerGap = SightSpacing.space2

    /// A panel's chart (B16: the `svg`'s 56 px).
    static let chartHeight: CGFloat = 56

    /// Between a legend key and the next (B16: `gap: 12px`, `space-3`).
    static let keyGap = SightSpacing.space3

    /// The disk panel's bar of used space (`.hbar`: 6 px).
    static let barHeight: CGFloat = 6

    /// The least width of the disk panel's bar (B16: `min-width: 32px`).
    static let barMinimumWidth: CGFloat = 32

    /// A row of a panel's list (`.tu`: 28 px, `size-row-compact`), with its line on top inside it.
    static let rowHeight = SightSize.sizeRowCompact

    /// The glyph in a row (`.app.s20`: 20 px).
    static let glyphSize: CGFloat = 20

    // MARK: The grid

    /// Between panels, across and down (B16: `gap: 12px`, `space-3`).
    static let gridGap = SightSpacing.space3

    /// The most columns (B16: three).
    static let maximumColumns = 3

    /// The narrowest a column may be before the grid goes from three columns to two. The widest panel header
    /// ("Network" with both rates) needs about 236 pt inside its padding (`SystemFitTests`), plus 24 for the padding
    /// and the border: the plan's 260 (M1-13 §1). With 924 pt of content (the first window) a column is 300; with
    /// 704 (the smallest window) three would be 227, so there are two.
    static let minimumColumnWidth: CGFloat = 260

    /// The width the grid is laid out at when no width is proposed: the first window's content (924).
    static let defaultWidth = WindowLayout.contentWidth(window: WindowLayout.firstSize.width)

    /// How many columns the grid has at a width of content (inside the window's insets): three while each is at least
    /// `minimumColumnWidth`, otherwise two (screen-spec B16: "at the 960 px minimum width the grid goes from three
    /// columns to two").
    static func columns(contentWidth: CGFloat) -> Int {
        let three = (contentWidth - CGFloat(maximumColumns - 1) * gridGap) / CGFloat(maximumColumns)
        return three >= minimumColumnWidth ? maximumColumns : 2
    }

    /// Where a cell of the grid goes: its row, its first column and how many columns it spans.
    struct Cell: Hashable {
        let row: Int
        let column: Int
        let span: Int
    }

    /// The cells of a grid of panels in order, and of the table after them if there is one. Panels fill the rows left
    /// to right. The table spans the empty cells of the last row when two or more are empty (B16's frame, with
    /// seven panels); otherwise it takes a row of its own, and at two columns always (a lead's ruling on M1-13, L5).
    static func placements(panelCount: Int, hasTable: Bool, columns: Int) -> [Cell] {
        let columns = max(columns, 1)
        var cells = (0 ..< max(panelCount, 0)).map { Cell(row: $0 / columns, column: $0 % columns, span: 1) }
        guard hasTable else { return cells }
        let used = max(panelCount, 0) % columns
        let empty = used == 0 ? 0 : columns - used
        if columns > 2, empty >= 2 {
            cells.append(Cell(row: max(panelCount, 0) / columns, column: used, span: empty))
        } else {
            let rows = (max(panelCount, 0) + columns - 1) / columns
            cells.append(Cell(row: rows, column: 0, span: columns))
        }
        return cells
    }

    // MARK: The table (`.tr`, `.th`)

    /// Between the table's columns (`.tr`: `column-gap: 12px`).
    static let columnGap = SightSpacing.space3

    /// The Processes column (B16: 80 px).
    static let processesColumn: CGFloat = 80

    /// The CPU column (B16: 64 px).
    static let cpuColumn: CGFloat = 64

    /// The Memory column (B16: 72 px).
    static let memoryColumn: CGFloat = 72

    /// The CPU detail's bar column, beside CPU (B17: 160 px).
    static let barColumn: CGFloat = 160

    /// The Power column. The frame's last two columns were 96 px each, for a network figure and an energy score; the
    /// network column is left out (no source), and "14.2 W" needs no more than the CPU column's 64.
    static let powerColumn: CGFloat = 64

    /// The column of a row's chevron, the least click target.
    static let chevronColumn = SightSize.sizeHit

    /// The table's header row (`.tr.th`: 28 px).
    static let tableHeaderHeight = SightSize.sizeRowCompact

    /// The table's title row: 10 above, 6 below (B16: `padding: 10px 12px 6px`, off the scale: 8 and 4) around a
    /// 14 pt line.
    static let titleRowPadding = (top: SightSpacing.space2, bottom: SightSpacing.space1)

    // MARK: States (F7)

    /// A skeleton's corners (`.skel`: 4 px, `radius-sm`).
    static let skeletonRadius = SightRadius.radiusSm

    /// A skeleton's line (`.skel`: 10 px).
    static let skeletonLine: CGFloat = 10

    /// A skeleton in a value's place (F7, loading: 64 × 20).
    static let skeletonValue = CGSize(width: 64, height: 20)

    /// A notice's least height (`.banner`: 36 px).
    static let noticeHeight: CGFloat = 36

    /// A notice's padding: 4 above, below and after, 12 before (`.banner`, `space-1` and `space-3`).
    static let noticePadding = EdgeInsets(
        top: SightSpacing.space1,
        leading: SightSpacing.space3,
        bottom: SightSpacing.space1,
        trailing: SightSpacing.space1
    )

    /// The dash of the outline of the box where an unavailable panel's chart would be (F7, unavailable: `1px dashed`
    /// in `line-strong`, corners `radius-md`, padded `space-2`): the stroke tokens' dash.
    static let noteDash = [SightStroke.strokeDashOn, SightStroke.strokeDashOff]
}
