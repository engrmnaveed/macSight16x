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

    // MARK: On every display

    /// Where the last answer ends at the lowest, from the panel's top. The largest text a MacBook Air offers is a
    /// display of 1024 by 640, of which the menu bar takes at most 37, and the panel hangs 6 under it.
    static let answersEnd: CGFloat = 640 - 37 - 6

    /// The most height who, what, where and why take together, beyond which they scroll: what `answersEnd` leaves
    /// beside the strip, the line above the answers and the answers at their highest. So whatever a program, a host or
    /// a reason is called, the answers are on the display.
    static let aboutMaximum = answersEnd - SightSize.sizeRowCompact - heldBackHeight - answersMaximum

    /// The answers at their highest, each with every line it may have.
    static let answersMaximum = [HoldPromptContent.Answer.keepStopped, .allowOnce, .allowForSession]
        .map { choiceHeight + CGFloat(lines($0) - 1) * TypeStyle.caption.lineHeight }
        .reduce(-choiceGap) { $0 + choiceGap + $1 }

    /// The most lines what an answer does may take. Its words need no more with every name in them as wide as names
    /// are drawn.
    static func lines(_ answer: HoldPromptContent.Answer) -> Int {
        switch answer {
        case .keepStopped: 2
        case .allowOnce: 1
        case .allowForSession, .addToScope: 3
        }
    }

    /// The widest a name is drawn in a type (`HoldNameFit`), so that however wide its letters are, the prompt needs no
    /// more lines than it has room for. Proposals: 40 usual letters, the most a name but a host's has, are whole in the
    /// sentence and in `caption`. Who and the step for the scope have their own (`whoName`, `stepName`).
    static func nameWidth(_ style: TypeStyle) -> CGFloat {
        switch style {
        // A line of the sentence.
        case .title: width - 2 * side
        // Where, two lines of 300: a registrable domain is whole there.
        case .dataSmall, .data: 560
        // The pause, between two other controls.
        case .control: 120
        default: 250
        }
    }

    // MARK: Who, what, where and why (C1b: `gap: 12px; padding: 16px 16px 14px`)

    /// Around them. What is under them is the line above the answers.
    static let aboutInsets = EdgeInsets(top: SightSpacing.space4, leading: side, bottom: 0, trailing: side)

    /// Above and below the line that says an answer is held back, whose place is always there (C1b has 14 px and no
    /// line between the reasons and the answers).
    static let heldBackInsets = EdgeInsets(
        top: SightSpacing.space1, leading: side, bottom: SightSpacing.space2, trailing: side
    )

    /// The line's place with what is around it.
    static let heldBackHeight = heldBackInsets.top + TypeStyle.caption.lineHeight + heldBackInsets.bottom

    /// Between them.
    static let aboutGap = SightSpacing.space3

    /// Between the parts of who (C1b: `gap: 8px`).
    static let whoGap = SightSpacing.space2

    /// Between the tile and the name: `gap` and the tile's own margin (C1b: `margin-right: 4px`).
    static let tileGap = SightSpacing.space2 + SightSpacing.space1

    /// The widest who's name is with the words before it ("A program named"), so that the chip beside it, 64 wide for
    /// an agent, stays on its line.
    static let whoName: CGFloat = 296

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

    /// The widest a name is drawn in the step for the scope: about a line and a half, so that the host an entry would
    /// be for is whole there, however long, unless its letters are the widest.
    static let stepName: CGFloat = 600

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
