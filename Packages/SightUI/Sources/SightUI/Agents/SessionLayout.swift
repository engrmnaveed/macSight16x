// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The session page's sizes that are not tokens, each with the frame it comes from (B7, X3; views.md §14.8). The rest
/// are tokens, and the tile and the chip take the Agents list's sizes (`AgentsLayout`).
enum SessionLayout {
    // MARK: The page and its header (B7: `.view` with `gap: 16px`)

    /// Between the header, the sentence, the timeline and the ledger (`gap: 16px`).
    static let pageGap = SightSpacing.space4

    /// Between the tile and the words beside it (`gap: 16px`).
    static let headerGap = SightSpacing.space4

    /// Between the name and the line under it (`gap: 4px`).
    static let headerLineGap = SightSpacing.space1

    /// Between the name and its chip (`gap: 8px`).
    static let chipGap = SightSpacing.space2

    // MARK: The timeline's card (B7: `padding: 12px 16px; gap: 8px`)

    /// Inside the card's edges.
    static let timelinePadding = EdgeInsets(
        top: SightSpacing.space3,
        leading: SightSpacing.space4,
        bottom: SightSpacing.space3,
        trailing: SightSpacing.space4
    )

    /// Between the title, the lanes and the line about files (`gap: 8px`).
    static let timelineGap = SightSpacing.space2

    /// Between a card's title and the words beside it (`gap: 12px`).
    static let titleGap = SightSpacing.space3

    /// Between a lane's name, the lane and its total (`gap: 12px`).
    static let laneColumnGap = SightSpacing.space3

    /// The column of the lanes' names (`width: 76px`) and that of their totals (`width: 112px`).
    static let laneNameWidth: CGFloat = 76
    static let laneTotalWidth: CGFloat = 112

    /// Between the lanes (`gap: 6px`).
    static let laneGap: CGFloat = 6

    /// The lanes' heights: Commands 18, Network 40, Files 18, the axis 12.
    static let commandsHeight: CGFloat = 18
    static let networkHeight: CGFloat = 40
    static let filesHeight: CGFloat = 18
    static let axisHeight: CGFloat = 12

    /// From the card's inner edge to where the lanes start: the axis and the scales' line start there too.
    static let laneLeading = laneNameWidth + laneColumnGap

    /// How wide a lane is in a content area of a width: what the page's insets, the card's padding and the two columns
    /// leave.
    static func laneWidth(content width: CGFloat) -> CGFloat {
        let insets = WindowLayout.contentInsets
        let outside = insets.leading + insets.trailing + timelinePadding.leading + timelinePadding.trailing
        return max(0, width - outside - laneNameWidth - laneTotalWidth - 2 * laneColumnGap)
    }

    // MARK: Commands (B7: `repeating-linear-gradient(to right, var(--ink-3) 0 1px, transparent 1px 3px)`)

    /// How wide a line is, and the least from one line's start to the next: the frame's densest band.
    static let commandLine: CGFloat = 1
    static let commandPeriod: CGFloat = 3

    /// Above and below the lines (`top: 2px; bottom: 2px`), and none with Increase Contrast (X3: `top: 0; bottom: 0`).
    static func commandInset(increasedContrast: Bool) -> CGFloat {
        increasedContrast ? 0 : SightSpacing.space0_5
    }

    // MARK: Network

    /// The tallest bar (`height: 34px`), which every other is measured against.
    static let barHeight: CGFloat = 34

    /// The least a bar is high or wide when data moved. One point is under 3% of the tallest; without it a small
    /// amount beside a large one would read as nothing at all. A proposal.
    static let barLeast: CGFloat = 1

    /// Between two bars that follow each other, so that slices are told apart. A proposal.
    static let barGap: CGFloat = 1

    /// A mark's glyph (`--z: 10px`) and its distance to the word (`gap: 4px`).
    static let markGlyph: CGFloat = 10
    static let markGap = SightSpacing.space1

    /// The height a row of marks takes above the bars: a `micro` line and `space-0.5` under it.
    static let markRow = TypeStyle.micro.lineHeight + SightSpacing.space0_5

    /// How much width a mark is given, from its glyph's start: "99 stopped" at weight 600 with room after it. Marks of
    /// one kind closer than this are drawn as one, with how many. A proposal.
    static let markRoom: CGFloat = 84

    // MARK: Files

    /// A read's diamond, across the square it is turned from (`width: 8px; height: 8px`), and where its words start,
    /// from its middle (`margin-left: 12px`).
    static let diamond: CGFloat = 8
    static let diamondTurn = Angle.degrees(45)
    static let readIndent = SightSpacing.space3

    /// From a read's row's top to its diamond (`top: 5px`), and above and below its words (`top: 2px`), so that the
    /// diamond is centred on their first line.
    static let diamondTop: CGFloat = 5
    static let readVertical = SightSpacing.space0_5

    /// The least width a read is given, from its diamond's middle: "Read your AWS credentials file" at weight 600 with
    /// room after it. Reads closer than this are drawn as one, with how many. A proposal.
    static let readRoom: CGFloat = 188

    /// The dashed border over the line about files (`1px dashed`; X3: `2px dashed`).
    static func filesBorder(increasedContrast: Bool) -> CGFloat {
        increasedContrast ? 2 : 1
    }

    /// From the top of that border to the words, the same at either width (`padding-top: 8px` under 1 px; X3:
    /// `padding-top: 7px` under 2 px).
    static let filesWordsTop = 1 + SightSpacing.space2

    // MARK: The axis (B7: `t-micro ink3`)

    /// The width a time or a day on the axis is given, centred on its place, with room beside it; a day's with its
    /// year; the time at the start's; and the end's, with ", now". A label that would not fit is left out. Proposals:
    /// the widest fit (`SessionRoomTests`), and at the smallest window B7's four times are all there.
    static let tickRoom: CGFloat = 56
    static let yearRoom: CGFloat = 72
    static let startRoom: CGFloat = 45.5
    static let endRoom: CGFloat = 80

    // MARK: The ledger (B7: `padding: 12px 0 8px`; `grid-template-columns: 124px minmax(0, 1fr) 84px 112px`)

    /// The column of cards beside the ledger, which later pieces draw, and its distance to it
    /// (`grid-template-columns: minmax(0, 1fr) 316px; gap: 24px`). The room is kept and nothing is drawn in it.
    static let besideWidth: CGFloat = 316
    static let besideGap = SightSpacing.space6

    /// The ledger's width at the first window, which is what B7's `1fr` comes to there, and the least it is in a
    /// narrower one, so that its columns keep their room.
    static let ledgerLeast: CGFloat = 584

    /// How wide the ledger is in a content area of a width: what the cards beside it leave, as B7's grid has it.
    static func ledgerWidth(content width: CGFloat) -> CGFloat {
        let insets = WindowLayout.contentInsets
        let room = max(0, width - insets.leading - insets.trailing)
        return min(room, max(ledgerLeast, room - besideWidth - besideGap))
    }

    /// Above the ledger's title and under its last row.
    static let ledgerTop = SightSpacing.space3
    static let ledgerBottom = SightSpacing.space2

    /// Between the ledger's title and its first row (`padding: 0 16px 6px`).
    static let ledgerTitleBottom: CGFloat = 6

    /// Before and after a row's cells (`padding: 0 16px`), and between them (`column-gap: 12px`).
    static let rowPadding = SightSpacing.space4
    static let rowGap = SightSpacing.space3

    /// Above and below a row's words, so that a row whose words wrap does not touch the next. One line is centred in
    /// the row's height.
    static let rowVertical = SightSpacing.space1

    /// The category's column and the amount's; the name takes what is left.
    static let categoryWidth: CGFloat = 124
    static let amountWidth: CGFloat = 112

    /// The status's column. B7 draws 84, which holds its "Stopped"; the guide's word is "Stopped by you", which needs
    /// more to stay on one line at weight 600 (`SessionRoomTests`).
    static let statusWidth: CGFloat = 92

    /// The least a row is high: `size-row-compact` (28). B7 draws 30, which no token is (design-outcome §7).
    static let rowHeight = SightSize.sizeRowCompact

    /// The square the status's glyph is centred in, before the name (`.g`, 12 px by default), and its distance to it
    /// (`gap: 8px`). The glyph itself is the destinations card's size (`NetworkLayout.statusGlyph`).
    static let statusGlyphBox: CGFloat = 12
    static let statusGlyphGap = SightSpacing.space2
}
