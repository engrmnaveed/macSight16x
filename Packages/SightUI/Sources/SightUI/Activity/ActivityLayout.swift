// SPDX-License-Identifier: Apache-2.0

import CoreGraphics

/// The activity timeline's sizes that are not tokens, each with the frame it comes from (B3; views.md §13.5). The rest
/// are tokens: a row is `size-row` high at least, with `space-4` before and after and `space-3` between its parts; the
/// card is the System card (`.card`); the Unavailable banner takes System's notice sizes (`.banner`).
enum ActivityLayout {
    /// The time column's width, the time set to its trailing edge (B3: `.ln>span:last-child`, 72 px).
    static let timeWidth: CGFloat = 72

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
