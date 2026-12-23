// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The hold prompt's sizes that are not tokens, each with the frame it comes from (C1b; views.md §12.13), and what
/// follows from them. The rest are tokens: its corners are `radius-xl`, the strip is `size-row-compact` high, an answer
/// and the footer `size-row-2`.
enum HoldLayout {
    /// The panel (C1b: 440 px).
    static let width: CGFloat = 440

    /// The panel's padding at each side, of the strip, the body and the answers (C1b: `padding: 0 16px`).
    static let side = SightSpacing.space4

    // MARK: The strip (C1b: `gap: 8px; height: 28px; padding: 0 16px`)

    /// Between the glyph, "Held" and the countdown.
    static let stripGap = SightSpacing.space2

    /// The pause glyph (`.g`: 12 px).
    static let stripGlyph: CGFloat = 12

    // MARK: Who, what, where and why (C1b: `gap: 12px; padding: 16px 16px 14px`)

    /// Around them.
    static let aboutInsets = EdgeInsets(
        top: SightSpacing.space4,
        leading: side,
        bottom: aboutBottom,
        trailing: side
    )

    /// Under them, over the answers (C1b: 14 px).
    private static let aboutBottom: CGFloat = 14

    /// Between them.
    static let aboutGap = SightSpacing.space3

    /// Between the parts of who (C1b: `gap: 8px`).
    static let whoGap = SightSpacing.space2

    /// Between the tile and the name: `gap` and the tile's own margin (C1b: `margin-right: 4px`).
    static let tileGap = SightSpacing.space2 + SightSpacing.space1

    /// Between Where and Why (C1b: `gap: 8px`).
    static let factGap = SightSpacing.space2

    /// The labels' column (C1b: `grid-template-columns: 96px minmax(0, 1fr)`).
    static let labelColumn: CGFloat = 96

    /// Between a label and its value (C1b: `column-gap: 12px`).
    static let labelGap = SightSpacing.space3

    /// Between the lines of a value (C1b: `gap: 2px`).
    static let lineGap = SightSpacing.space0_5

    // MARK: The answers (C1b: `gap: 8px; padding: 0 16px 16px`)

    /// Between two answers, and between the parts of the step for the scope.
    static let choiceGap = SightSpacing.space2

    /// Under the answers, or the lines under them.
    static let choicesBottom = SightSpacing.space4

    /// An answer's height, at least (C1b: `height: 44px`). Words that need a further line make it higher.
    static let choiceHeight = SightSize.sizeRow2

    /// Inside an answer, at each side (C1b: `padding: 0 12px`).
    static let choiceSide = SightSpacing.space3

    /// Inside an answer, above and below: what its height leaves beside one line of each, 6.
    static let choicePadding = (choiceHeight - TypeStyle.bodyStrong.lineHeight - TypeStyle.caption.lineHeight) / 2

    /// Between the answers and the lines under them, which no frame draws: as between the parts above.
    static let notesTop = SightSpacing.space3

    // MARK: The footer (C1b: `gap: 4px; height: 44px; padding: 0 8px 0 16px`)

    /// Between its controls.
    static let footerGap = SightSpacing.space1

    /// At its trailing edge.
    static let footerTrailing = SightSpacing.space2

    // MARK: The details, which no frame draws

    /// Around them.
    static let detailsInsets = EdgeInsets(
        top: SightSpacing.space3,
        leading: side,
        bottom: SightSpacing.space4,
        trailing: side
    )

    /// The most height they take, beyond which they scroll: 240. A proposal. With it the longest prompt still shows
    /// its answers whole on every display, since the details are under them.
    static let detailsMaximum: CGFloat = 240
}
