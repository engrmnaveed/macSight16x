// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The Agents section's sizes that are not tokens, each with the frame it comes from (B6, F3; views.md §14.4). The
/// rest are tokens: a two-line row is `size-row-2` (44, decision #6 a), a compact row and a group header
/// `size-row-compact` (28), a disclosure row `size-row` (36, where B6 draws 40), the card is System's card, and the
/// banners and the Unavailable card use System's notice sizes.
enum AgentsLayout {
    // MARK: The tile (B6: `.app`, `.app.s20`, `.app.s36`, `.app.s48`)

    /// A tile's sides: 20 in the compact rows and the open Apps rows (`.app.s20`), 28 in the list's rows (`.app`), 36
    /// in the classify sheet (`.app.s36`, C5) and 48 in a session's header (`.app.s48`, B7).
    enum TileSize: CGFloat, CaseIterable, Sendable {
        case small = 20
        case row = 28
        case sheet = 36
        case header = 48
    }

    /// A tile's corners: 0.24 of its side (`.app`).
    static let tileRadius: CGFloat = 0.24

    /// The glyph in a tile: half its side (`.app>.g`: `--z: calc(var(--a) * .5)`).
    static let tileGlyph: CGFloat = 0.5

    /// An agent's or a bot's badge: a circle half the tile's side (`.app>.bdg`).
    static let badge: CGFloat = 0.5

    /// How far the badge stands past the tile's trailing and bottom edges: 0.16 of the tile (`.app>.bdg`).
    static let badgeOverhang: CGFloat = 0.16

    /// The badge's glyph: 0.32 of the tile (`.app>.bdg>.g`).
    static let badgeGlyph: CGFloat = 0.32

    // MARK: The page (B6: `.view` with `gap: 16px`)

    /// Between the status line and the cards, and between the cards (B6: `gap: 16px`, `space-4`).
    static let pageGap = SightSpacing.space4

    /// A group's label, over its rows (B6: `h2.lbl` with `padding: 12px 16px 8px`): `space-3` above, `space-2` below.
    static let labelPadding = EdgeInsets(
        top: SightSpacing.space3,
        leading: SightSpacing.space4,
        bottom: SightSpacing.space2,
        trailing: SightSpacing.space4
    )

    // MARK: A row (B6: `grid-template-columns: 28px 220px minmax(0, 1fr) 200px 64px 72px`, `column-gap: 16px`)

    /// Before and after a row's cells (B6: `padding: 0 16px`, `space-4`).
    static let rowPadding = SightSpacing.space4

    /// Above and below a row's lines. Two lines are 32 high and fit a 44 row with room to spare; a third line, which no
    /// frame draws, makes the row taller instead of touching its hairlines.
    static let rowVertical = SightSpacing.space1

    /// Between a row's columns (`column-gap: 16px`).
    static let columnGap = SightSpacing.space4

    /// The name column at its widest (`220px`), and the least it narrows to in a narrow window (a proposal: the
    /// widest state line the sample day has, "Idle 22 min · active 1 h 35 min today", measures 191 at `caption`, so
    /// a figure in it is never cut; `AgentsGeometryTests`).
    static let titleWidth: CGFloat = 220
    static let titleMinimum: CGFloat = 196

    /// The middle cell's least (the frame's is `minmax(0, 1fr)`, so it keeps none; a proposal): the widest totals line
    /// the sample day has, "14 services, 2 new · sent 3.4 MB", measures 172 at `caption`, and "Reachable from your
    /// network" with its triangle 168. A figure is never cut (views.md §2), so it keeps this much at every window.
    static let middleMinimum: CGFloat = 180

    /// The scope cell at its widest (`200px`) and the least it narrows to (a proposal: "Messaging bot scope" measures
    /// 129.5 at `body`).
    static let scopeWidth: CGFloat = 200
    static let scopeMinimum: CGFloat = 136

    /// The sparkline's column (`64px`) and its height (`.spk`: 16).
    static let sparklineWidth: CGFloat = 64
    static let sparklineHeight: CGFloat = 16

    /// The Pause column (`72px`).
    static let pauseWidth: CGFloat = 72

    /// Which optional columns a card draws: one set for every row of a card, so the columns line up.
    struct Variant: Hashable, Sendable {
        let hasScope: Bool
        let hasSparkline: Bool
        let hasPause: Bool

        /// The columns in the variant: the tile, the name, the middle, and those of the three optional ones it has.
        var columnCount: Int {
            3 + (hasScope ? 1 : 0) + (hasSparkline ? 1 : 0) + (hasPause ? 1 : 0)
        }
    }

    /// The three variants a card is tried in, widest first: every optional column the page gives, then without the
    /// sparkline, then without the scope as well. Where the page gives no sparkline or no scope, neighbours are the
    /// same variant, which costs nothing. Pause stays at every width: a control a person may need is the last to go.
    /// A column that goes leaves no gap, and its words are read by VoiceOver only while it is drawn.
    static func variants(hasScope: Bool, hasSparkline: Bool, hasPause: Bool) -> [Variant] {
        [
            Variant(hasScope: hasScope, hasSparkline: hasSparkline, hasPause: hasPause),
            Variant(hasScope: hasScope, hasSparkline: false, hasPause: hasPause),
            Variant(hasScope: false, hasSparkline: false, hasPause: hasPause),
        ]
    }

    /// The columns of a row, left to right: the tile, then the name, the middle and the optional ones, as wide as the
    /// variant gives them.
    struct Columns: Equatable {
        let tile: CGFloat
        let title: CGFloat
        let middle: CGFloat
        let scope: CGFloat?
        let sparkline: CGFloat?
        let pause: CGFloat?

        /// The widths in the order the cells are laid out.
        var widths: [CGFloat] {
            [tile, title, middle] + [scope, sparkline, pause].compactMap(\.self)
        }
    }

    /// The least a row's cells take in a variant, padding left out: every column at its least, with the gaps.
    static func minimumWidth(_ variant: Variant) -> CGFloat {
        let fixed = TileSize.row.rawValue + titleMinimum + middleMinimum
            + (variant.hasScope ? scopeMinimum : 0)
            + (variant.hasSparkline ? sparklineWidth : 0)
            + (variant.hasPause ? pauseWidth : 0)
        return fixed + CGFloat(variant.columnCount - 1) * columnGap
    }

    /// The least a card is wide for a variant: its rows' cells and their padding on both sides.
    static func minimumCardWidth(_ variant: Variant) -> CGFloat {
        minimumWidth(variant) + 2 * rowPadding
    }

    /// The columns of a row whose cells have `width` (its padding left out), in a variant. The fixed columns keep their
    /// widths. The name and the scope take their widest, and give up room to their least when the middle would fall
    /// under its own: the scope first, then the name. The middle takes the room left.
    static func columns(width: CGFloat, _ variant: Variant) -> Columns {
        let gaps = CGFloat(variant.columnCount - 1) * columnGap
        let tile = TileSize.row.rawValue
        let sparkline = variant.hasSparkline ? sparklineWidth : 0
        let pause = variant.hasPause ? pauseWidth : 0
        let room = width - gaps - tile - sparkline - pause
        let scopeIdeal = variant.hasScope ? scopeWidth : 0
        let scopeLeast = variant.hasScope ? scopeMinimum : 0
        var deficit = max(0, scopeIdeal + titleWidth + middleMinimum - room)
        let scope = max(scopeLeast, scopeIdeal - deficit)
        deficit -= scopeIdeal - scope
        let title = max(titleMinimum, titleWidth - deficit)
        let middle = max(0, room - scope - title)
        return Columns(
            tile: tile,
            title: title,
            middle: middle,
            scope: variant.hasScope ? scope : nil,
            sparkline: variant.hasSparkline ? sparklineWidth : nil,
            pause: variant.hasPause ? pauseWidth : nil
        )
    }

    // MARK: A compact row (F3: `.crow`, `.ghead`)

    /// A compact row's columns (`20px minmax(0, 1.3fr) minmax(0, 1fr) 84px`), `space-3` apart.
    static let crowdGap = SightSpacing.space3

    /// Before and after a compact row's cells (`padding: 0 20px 0 12px`): `space-3` and `space-5`.
    static let crowdLeading = SightSpacing.space3
    static let crowdTrailing = SightSpacing.space5

    /// The sent column of a compact row (`84px`).
    static let crowdSentWidth: CGFloat = 84

    /// How much wider the name column is than the state's (`1.3fr` against `1fr`).
    static let crowdNameShare: CGFloat = 1.3

    /// The widths of a compact row's four columns for cells of `width`, the padding left out.
    static func crowdColumns(width: CGFloat) -> [CGFloat] {
        let tile = TileSize.small.rawValue
        let room = max(0, width - 3 * crowdGap - tile - crowdSentWidth)
        let name = room * crowdNameShare / (crowdNameShare + 1)
        return [tile, name, room - name, crowdSentWidth]
    }

    // MARK: A disclosure row (B6: `min-height: 40px` in a card with `padding: 4px`)

    /// Around the disclosure rows' card (B6: `padding: 4px`, `space-1`).
    static let disclosurePadding = SightSpacing.space1

    /// A disclosure row's chevron (`.g.chev`, 12 px) and its leading space with the title, the row's own (`gap: 12px`).
    static let chevron: CGFloat = 12

    /// An open row's entries are indented past the chevron, so their tiles stand under the title.
    static var entryIndent: CGFloat {
        SightSpacing.space3 + chevron + SightSpacing.space3
    }

    // MARK: The states (F3)

    /// The skeleton's blocks (F3, Loading): the status line's width (300 × 14), a group label's (48 × 10) and each
    /// row's two text columns, a name's and a line's, with the line's height 8.
    static let skeletonStatusWidth: CGFloat = 300
    static let skeletonStatusHeight: CGFloat = 14
    static let skeletonLabelWidth: CGFloat = 48

    /// Above and below the skeleton's label block (F3: `padding: 14px 16px 10px`; the label's 14 high line, 12 and 8
    /// around it, with the block's 10 high).
    static let skeletonLabelTop: CGFloat = 14
    static let skeletonLabelBottom: CGFloat = 10

    /// The dashed circle of the Offline banner (F3: `.g.dash`, 12 px, the frames' default glyph).
    static let bannerGlyph: CGFloat = 12
    static let skeletonLineHeight: CGFloat = 8
    static let skeletonNameWidths: [CGFloat] = [120, 84, 72, 100]
    static let skeletonLineWidths: [CGFloat] = [180, 200, 150, 170]
    static let skeletonSecondNameWidths: [CGFloat] = [96, 128, 104, 88]
    static let skeletonSecondLineWidths: [CGFloat] = [160, 140, 150, 170]

    /// The Unavailable card: padding 20, 8 between its parts, its sentence at most 440 wide (F3: `padding: 20px`,
    /// `gap: 8px`, `max-width: 440px`), and the dashed circle 16.
    static let unavailablePadding = SightSpacing.space5
    static let unavailableDetailWidth: CGFloat = 440
    static let unavailableGlyph: CGFloat = 16

    /// The filter field of the crowded form: 28 high (`.field`), its clear button 20 (F3: `width: 20px`).
    static let clearButton: CGFloat = 20

    /// The exposure's warning triangle and a notice chip's glyph (`.g.tri.z10`, `.chip>.g`: 10 px).
    static let smallGlyph: CGFloat = 10

    /// A notice chip's height (`.chip`, 20 px).
    static let chipHeight: CGFloat = 20

    /// Between a possible agent's name and its chip (`gap: 8px`).
    static let nameChipGap = SightSpacing.space2
}
