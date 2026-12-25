// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The activity timeline's sizes that are not tokens, each with the frame it comes from (B3; views.md §13.5). The rest
/// are tokens: a row is `size-row` high at least, with `space-4` before and after and `space-3` between its parts; the
/// card is the System card (`.card`); the banners take System's notice sizes (`.banner`).
enum ActivityLayout {
    /// Around the banners and the chips: the content's insets above and at the sides, and `space-3` under them, the
    /// gap of B3's `.view` (`gap: 12px`).
    static let aboveChips = EdgeInsets(
        top: WindowLayout.contentInsets.top,
        leading: WindowLayout.contentInsets.leading,
        bottom: SightSpacing.space3,
        trailing: WindowLayout.contentInsets.trailing
    )

    /// Around the card under the chips: the content's insets at the sides and below, none above.
    static let belowChips = EdgeInsets(
        top: 0,
        leading: WindowLayout.contentInsets.leading,
        bottom: WindowLayout.contentInsets.bottom,
        trailing: WindowLayout.contentInsets.trailing
    )

    /// A group's header (B3: `.grp`, 24 px).
    static let groupHeader: CGFloat = 24

    /// The words of an hour's header that folds, at least this wide, so that the programs of today's hours start on one
    /// line down the page: the widest, "10:00 AM to 11:00 AM", is about 121 in `caption` (`ActivityOpenGeometryTests`).
    static let hourHeading: CGFloat = 128

    /// The space a chevron takes before a row's mark, with the gap after it (B6: `.g.chev`, 12 px, and the row's own
    /// 12 px gap). A timeline with nothing that opens has none, so its rows are B3's.
    static let chevronSpace = AgentsLayout.chevron + SightSpacing.space3

    /// Under an open line's last address.
    static let belowAddresses = SightSpacing.space3

    /// Between two addresses of an open line.
    static let addressGap = SightSpacing.space1

    /// The skeleton rows' sentence blocks (F2, Loading: `.skel` at `max-width` 300, 240, 340, 200, 280 and 260 px).
    static let skeletonWidths: [CGFloat] = [300, 240, 340, 200, 280, 260]

    /// The skeleton rows' time block (F2, Loading: 32 px).
    static let skeletonTime: CGFloat = 32

    /// The Empty state's second sentence at most this wide (F2, Empty: `max-width: 360px`).
    static let emptyWidth: CGFloat = 360

    /// The time column's width, the time set to its trailing edge: wide enough for the widest time the formatter
    /// gives, "59 seconds ago" at `caption` (about 82 pt), where B3's `.ln>span:last-child` is 72 px, which only the
    /// frame's "31 min ago" had to fit (P2's review, finding 4; `ActivityGeometryTests`).
    static let timeWidth: CGFloat = 88

    /// The actor's tile (B3: `.app.s20`, 20 px).
    static let tile: CGFloat = 20

    /// The tile's corners: 0.24 of its side (`.app`), 4.8.
    static let tileRadius: CGFloat = tile * 0.24

    /// The glyph in the tile: the 10 px of `.app.s20`'s type, the design system's smallest (design-outcome §4).
    static let tileGlyph: CGFloat = 10

    /// An agent's or a bot's badge: a circle half the tile's side (`.app>.bdg`), 10.
    static let badge: CGFloat = tile * 0.5

    /// How far the badge stands past the tile's trailing and bottom edges: 0.16 of the tile (`.app>.bdg`), 3.2.
    static let badgeOverhang: CGFloat = tile * 0.16

    /// The badge's glyph: 0.32 of the tile (`.app>.bdg>.g`), 6.4.
    static let badgeGlyph: CGFloat = tile * 0.32

    // MARK: The 4× table (B4; views.md §13.10)

    /// The Time column: 76, where B4's `.r4` has 68 for "10:01:12" in a 24-hour clock. The widest clock time with
    /// seconds the formatter gives in US English, "10:00:00 PM", is 75 in `data-small` (`ActivityTableGeometryTests`).
    static let timeColumn: CGFloat = 76

    /// The Actor column (B4: `.r4`, 124 px).
    static let actorColumn: CGFloat = 124

    /// The least the What happened column keeps (B4: `minmax(0, 1fr)`, so the frame keeps none; a proposal). Below
    /// it, Destination gives up room down to `destinationMinimum`, and then Sent and Received leave the table
    /// (`showsAmounts`), so it holds at every window from the smallest (`ActivityTableGeometryTests`).
    static let whatMinimum: CGFloat = 120

    /// The Destination column (B4: `.r4`, 200 px), at its widest.
    static let destinationColumn: CGFloat = 200

    /// The least the Destination column narrows to in a narrow window (not in B4, which is drawn at one width).
    static let destinationMinimum: CGFloat = 120

    /// The Sent and Received columns: 84, where B4 has 60 and 68, which only its figures ("2.1 MB") had to fit. The
    /// cells' words are wider at `caption`: "Not known yet" 75.5, "At least 999 KB" 81.5; and a held upload's at
    /// `data`: "0 of 1.2 MB" 82 (`ActivityTableGeometryTests`).
    static let amountColumn: CGFloat = 84

    /// The Verdict column: 120, where B4 has 92, which only "In scope" (75.5 as a chip) and "Stopped" had to fit.
    /// "Stopped by you" is 115 (`ActivityTableGeometryTests`); "Held, answer not known" is wider and is cut at its end,
    /// whole in the row's VoiceOver reading.
    static let verdictColumn: CGFloat = 120

    /// Between the actor's mark and its name (B4: `.who`, `gap: 6px`).
    static let actorGap: CGFloat = 6

    /// The verdict chip's height (`.chip`, 20 px).
    static let chipHeight: CGFloat = 20

    /// The verdict chip's glyph (`.chip>.g`, 10 px).
    static let chipGlyph: CGFloat = 10

    /// The sort glyph beside a header's title (B4: `.g.chev.z10`, 10 px).
    static let sortGlyph: CGFloat = 10

    // MARK: The detail strip (B4, "Selected event"; views.md §13.11)

    /// Around the card of rows while the strip shows under it: the content's insets at the sides, none above, and none
    /// below, where the strip's own space stands.
    static let aboveStrip = EdgeInsets(
        top: 0,
        leading: WindowLayout.contentInsets.leading,
        bottom: 0,
        trailing: WindowLayout.contentInsets.trailing
    )

    /// Around the strip: `space-3` above, B4's `.view` gap between the two cards (`gap: 12px`), and the content's
    /// insets at the sides and below.
    static let aroundStrip = EdgeInsets(
        top: SightSpacing.space3,
        leading: WindowLayout.contentInsets.leading,
        bottom: WindowLayout.contentInsets.bottom,
        trailing: WindowLayout.contentInsets.trailing
    )

    /// Inside the strip (B4: `padding: 12px 12px 12px 16px`): `space-3`, and `space-4` at the leading side.
    static let stripPadding = EdgeInsets(
        top: SightSpacing.space3,
        leading: SightSpacing.space4,
        bottom: SightSpacing.space3,
        trailing: SightSpacing.space3
    )

    /// Between the strip's sentence and its fields (B4: `gap: 10px`).
    static let stripGap: CGFloat = 10

    /// How many rows of the table a window keeps above the strip, whatever the strip holds, the smallest one with the
    /// Offline notice shown as well (views.md §13.12; a proposal: B4 draws one window).
    static let rowsAboveStrip = 5

    /// The room a strip that scrolls keeps for its fields under a sentence that stays whole: one row of them, a title
    /// in `caption` (14) over a value in `body` (18). A sentence that leaves less than this makes the whole strip
    /// scroll.
    static let stripFieldRow: CGFloat = 32

    /// The table's least height with `rowsAboveStrip` rows: its header and the rows, each with its hairline. The table
    /// that scrolls is never given less while a strip is shown (`ActivityTableView`). (On the main actor, as the
    /// hairline's width is, and so are the cap's members below: the views and the tests that read them are.)
    @MainActor static var tableMinimum: CGFloat {
        SightSize.sizeRowCompact + CGFloat(rowsAboveStrip) * (SightSize.sizeRow + HairlineDivider.width)
    }

    /// The least the strip is allowed, its padding included: what the smallest window leaves under the chips and the
    /// Offline notice, the header and `rowsAboveStrip` rows, the gap above the strip and the content's inset below it.
    @MainActor static var stripFloor: CGFloat {
        let window = WindowLayout.detailSize(window: WindowLayout.minimumSize).height
        let chips = aboveChips.top + WindowLayout.segmentedHeight + aboveChips.bottom
        let notice = SystemLayout.noticeHeight + SightSpacing.space3
        return window - chips - notice - tableMinimum - aroundStrip.top - aroundStrip.bottom
    }

    /// The most the strip is high, its padding included, in a table view given `available` of height under the chips
    /// and the Offline notice: the larger of `stripFloor` and what `available` leaves above `rowsAboveStrip` rows, the
    /// gap above the strip and the content's inset below it. So a strip is cut only when the window cannot hold it with
    /// five rows. A strip with more to show scrolls inside this height (views.md §13.12); one that needs less is no
    /// taller than it needs.
    @MainActor static func stripMaximum(available: CGFloat) -> CGFloat {
        max(stripFloor, available - tableMinimum - aroundStrip.top - aroundStrip.bottom)
    }

    /// The most the strip's own content is high, inside its padding.
    @MainActor static func stripContentMaximum(available: CGFloat) -> CGFloat {
        stripMaximum(available: available) - stripPadding.top - stripPadding.bottom
    }

    /// The fields' columns, of one width each (B4: `repeat(4, minmax(0, 1fr))`), `space-6` apart, their rows `space-2`
    /// apart (`gap: 8px 24px`).
    static let stripColumns = 4

    /// "What is this?" beside the Verdict field's title: a circle 16 across (B4: `.q`), its target `size-hit` (28) as
    /// the frame's `.q::before` (`inset: -6px`) makes it.
    static let question: CGFloat = 16

    /// The question mark in the circle (B4: `.q`, `font-size: 10px`).
    static let questionGlyph: CGFloat = 10

    /// Between the Verdict field's title and its "What is this?", and between the verdict's glyph and its word (B4:
    /// `gap: 6px`).
    static let fieldGap: CGFloat = 6

    /// The width of the words "What is this?" opens. No frame draws them; a proposal, in line with the Empty state's
    /// sentence (F2: `max-width: 360px`) less the popover's margins.
    static let explanationWidth: CGFloat = 280

    /// The width of one of the strip's fields in a strip of `width`, padding left out: the room shared by
    /// `stripColumns`, `space-6` apart.
    static func stripColumn(width: CGFloat) -> CGFloat {
        let columns = CGFloat(stripColumns)
        return max(0, (width - (columns - 1) * SightSpacing.space6) / columns)
    }

    /// Whether a row of `width` shows Sent and Received: only when, with them and with Destination at its floor, What
    /// happened keeps at least `whatMinimum`. In a window too narrow for all seven columns the amounts leave the table,
    /// and when, who, what happened, where and the verdict stay (the lead's ruling F2 on M2-11's table; a proposal).
    /// The amounts stay in each row's VoiceOver reading.
    static func showsAmounts(width: CGFloat) -> Bool {
        width >= amountsRowWidth
    }

    /// The narrowest row that shows Sent and Received: the seven columns with Destination and What happened at their
    /// floors, the gaps and the padding (824).
    static var amountsRowWidth: CGFloat {
        let columns = [timeColumn, actorColumn, whatMinimum, destinationMinimum, amountColumn, amountColumn]
        return (columns + [verdictColumn]).reduce(0, +) + 6 * SightSpacing.space3 + 2 * SightSpacing.space3
    }

    /// The table's column widths, in B4's order (Time, Actor, What happened, Destination, then Sent and Received when
    /// they are shown, then Verdict), for a row of `width` with its padding and the gaps between columns: every column
    /// at its own width, and What happened the room left; when that is less than `whatMinimum`, Destination gives up
    /// room down to `destinationMinimum` first.
    static func tableColumns(width: CGFloat, showsAmounts: Bool) -> [CGFloat] {
        let room = room(width, showsAmounts: showsAmounts)
        let destination = min(destinationColumn, max(destinationMinimum, room - whatMinimum))
        let what = max(0, room - destination)
        let amounts = showsAmounts ? [amountColumn, amountColumn] : []
        return [timeColumn, actorColumn, what, destination] + amounts + [verdictColumn]
    }

    /// The table's column widths for a row of `width`, with the amounts shown or not as `showsAmounts(width:)` says.
    static func tableColumns(width: CGFloat) -> [CGFloat] {
        tableColumns(width: width, showsAmounts: showsAmounts(width: width))
    }

    /// The room What happened and Destination share in a row of `width`: what the padding, the gaps and the other
    /// columns leave.
    private static func room(_ width: CGFloat, showsAmounts: Bool) -> CGFloat {
        let columns = showsAmounts ? 7 : 5
        let fixed = timeColumn + actorColumn + verdictColumn + (showsAmounts ? 2 * amountColumn : 0)
        let gaps = CGFloat(columns - 1) * SightSpacing.space3
        return max(0, width - 2 * SightSpacing.space3 - gaps - fixed)
    }
}
