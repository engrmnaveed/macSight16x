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
}
