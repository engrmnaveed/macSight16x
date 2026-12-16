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

    // MARK: The 4× table (B4; views.md §13.9)

    /// The Time column (B4: `.r4`'s first track, 68 px).
    static let timeColumn: CGFloat = 68

    /// The Actor column (B4: `.r4`, 124 px).
    static let actorColumn: CGFloat = 124

    /// The least the What happened column keeps before the Destination column gives up room (B4: `minmax(0, 1fr)`, so
    /// the frame keeps none; a proposal, so a narrow window still shows the start of the phrase).
    static let whatMinimum: CGFloat = 120

    /// The Destination column (B4: `.r4`, 200 px), at its widest.
    static let destinationColumn: CGFloat = 200

    /// The least the Destination column narrows to in a narrow window (not in B4, which is drawn at one width).
    static let destinationMinimum: CGFloat = 120

    /// The Sent and Received columns: 84, where B4 has 60 and 68, which only its figures ("2.1 MB") had to fit. The
    /// cells' words are wider at `caption`: "Not known yet" 75.5, "At least 999 KB" 81.5
    /// (`ActivityTableGeometryTests`).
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

    /// The table's column widths, in B4's order (Time, Actor, What happened, Destination, Sent, Received, Verdict), for
    /// a row of `width` with its padding and the gaps between columns: every column at its own width, and What
    /// happened the room left; when that is less than `whatMinimum`, the Destination column gives up room down to
    /// `destinationMinimum` first.
    static func tableColumns(width: CGFloat) -> [CGFloat] {
        let fixed = timeColumn + actorColumn + 2 * amountColumn + verdictColumn
        let room = max(0, width - 2 * SightSpacing.space3 - 6 * SightSpacing.space3 - fixed)
        let destination = min(destinationColumn, max(destinationMinimum, room - whatMinimum))
        return [
            timeColumn,
            actorColumn,
            max(0, room - destination),
            destination,
            amountColumn,
            amountColumn,
            verdictColumn,
        ]
    }
}
