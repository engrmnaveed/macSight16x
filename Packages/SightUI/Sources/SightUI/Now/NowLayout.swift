// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The Now page's sizes that are not tokens, each with the frame it comes from (B1), and what follows from them
/// (docs/engineering/views.md §16.4). The page stands in the content's insets (`WindowLayout.contentInsets`).
enum NowLayout {
    /// Between the status, the agents with the lines, and the vitals, and between the two columns (`.view`: 24 px).
    static let gap = SightSpacing.space6

    /// Above the status, inside the content's inset (B1: `padding-top: 4px`), and between its two lines.
    static let statusTop = SightSpacing.space1
    static let statusGap = SightSpacing.space1

    /// Between a column's heading and what is under it (`gap: 8px`).
    static let headingGap = SightSpacing.space2

    // MARK: The agents

    /// Around a row of the card (`padding: 12px 16px`), and between its tile and its words (`column-gap: 12px`).
    static let rowPadding = EdgeInsets(
        top: SightSpacing.space3,
        leading: SightSpacing.space4,
        bottom: SightSpacing.space3,
        trailing: SightSpacing.space4
    )
    static let rowGap = SightSpacing.space3

    /// Between a row's lines (`gap: 2px`), and between its name and what goes with it (`gap: 8px`).
    static let lineGap = SightSpacing.space0_5
    static let nameGap = SightSpacing.space2

    /// The least of a project that is drawn where it does not fit beside its name: a letter or two and the mark that
    /// says it is cut. The frame has no such row.
    static let leastProject: CGFloat = 24

    /// The card's width beside the lines: the frame's 548 at the artboard's size, less the sketch of what an agent
    /// sends (216), which is for a later version, and the gap before it. So a row's words keep the frame's 240 and the
    /// card has no hole where the sketch stood. The lines take the rest of the page.
    static let cardWidth: CGFloat = 320

    // MARK: The lines

    /// Between a line's mark, its sentence and its time (`gap: 8px`), above and below them (`padding: 8px 0`), and
    /// above the time, whose type is smaller (`padding-top: 2px`).
    static let entryGap = SightSpacing.space2
    static let entryPadding = SightSpacing.space2
    static let timeTop = SightSpacing.space0_5

    // MARK: The vitals

    /// Above the vitals, under their line (`padding-top: 12px`), and at each side of a tile but at the page's edges
    /// (`padding: 0 16px`).
    static let vitalsTop = SightSpacing.space3
    static let tilePadding = SightSpacing.space4

    /// Between a tile's words and its line, and under the line, which so stands on the figure's baseline
    /// (`gap: 12px`, `padding-bottom: 5px`).
    static let tileGap = SightSpacing.space3
    static let sparklineBottom: CGFloat = 5

    /// A tile's line (`64 × 16`). It gives way to a figure that is wider than its room.
    static let sparkline = CGSize(width: 64, height: 16)

    // MARK: The skeletons

    /// The two blocks in the place of the status, and each one's line.
    static let statusBlock = CGSize(width: 180, height: 20)
    static let statusDetailBlock = CGSize(width: 260, height: 10)

    /// The blocks in the place of each row's name, sentence and places, and of each line's sentence and time.
    static let nameBlocks: [CGFloat] = [150, 176, 112, 160]
    static let sentenceBlocks: [CGFloat] = [132, 148, 120, 140]
    static let placesBlock: CGFloat = 96
    static let entryBlocks: [CGFloat] = [260, 220, 280, 200, 240]
    static let timeBlock: CGFloat = 48
    static let headingBlock: CGFloat = 112
}
