// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The sizes of what stands under Glance's strip that are not tokens, each with the frame it comes from (A3 §3, §4;
/// F1), and what follows from them (docs/engineering/views.md §16.2).
///
/// The rest are tokens: a row is `size-row-2`, the line for the rest and the line for what else is online `size-row`,
/// and a heading, a place, a program and a line to the window `size-row-compact`.
enum GlanceActorsLayout {
    /// Around the rows of a section (A3: `padding: 0 4px`), and before and after the parts of each (`padding: 0 8px`).
    static let sectionInset = SightSpacing.space1
    static let rowPadding = SightSpacing.space2

    /// Where a row's words begin and its button ends, from the edge of the content: a sentence that is no row stands
    /// there as well (A3, F1: 12 px).
    static var edge: CGFloat {
        sectionInset + rowPadding
    }

    /// Between a row's tile, its words and its button (`.row`: `gap: 12px`).
    static let rowGap = SightSpacing.space3

    /// Before an open row's places, inside its section, so that they stand under the row's name (A3: `48px`).
    static var placesIndent: CGFloat {
        rowPadding + AgentsLayout.TileSize.row.rawValue + rowGap
    }

    /// Between a place's name, what goes with it and its amounts (A3: `gap: 8px`).
    static let placeGap = SightSpacing.space2

    /// The column of what was sent, at its narrowest, so that the amounts of short names line up (A3: `width: 60px`).
    static let sentWidth: CGFloat = 60

    /// The dashed circle of the line that says connections cannot be seen (F1: `.g.dash.z14`).
    static let unavailableGlyph: CGFloat = 14

    /// Around the centered sentence of a day on which nothing was online (F1: `padding: 24px 20px`).
    static let emptyPadding = EdgeInsets(
        top: SightSpacing.space6,
        leading: SightSpacing.space5,
        bottom: SightSpacing.space6,
        trailing: SightSpacing.space5
    )

    // MARK: The skeletons (F1, Loading)

    /// The two blocks in the place of the status (`150 × 12`, `96 × 8`).
    static let statusBlock = CGSize(width: 150, height: 12)
    static let statusDetailBlock = CGSize(width: 96, height: 8)

    /// The blocks in the place of each row's name and of its line (10 and 8 high), and of the line under the rows.
    static let nameBlocks: [CGFloat] = [124, 148, 88, 132]
    static let lineBlocks: [CGFloat] = [168, 112, 180, 96]
    static let lineBlockHeight: CGFloat = 8
    static let onlineBlock: CGFloat = 196
}
