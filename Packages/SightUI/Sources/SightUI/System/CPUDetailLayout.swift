// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Sizes of the CPU detail that the frame B17 fixes and no token holds, each with its source.
///
/// Everything else is a design-system token. A size only the frame's CSS had, off the spacing scale, was snapped to
/// the scale; each such difference is listed in `docs/engineering/views.md` §10. The table's columns are System's
/// (`SystemLayout`), with the bar column B17 adds.
enum CPUDetailLayout {
    // MARK: The page

    /// Between the three parts of the page (B17: `.view` with `gap: 12px`, `space-3`).
    static let sectionGap = SightSpacing.space3

    // MARK: The now block (B17: `section[aria-label="CPU now"]`)

    /// The block's width (B17: 256 px).
    static let nowWidth: CGFloat = 256

    /// Between the big number and the rows under it (B17: `gap: 8px`).
    static let nowGap = SightSpacing.space2

    /// Between the big number and its second line (B17: `gap: 8px`).
    static let headlineGap = SightSpacing.space2

    /// A row's height at the least: the line of `data`, in which the frame sets the figures (`.num`, 12 px, an 18 px
    /// line), so a row keeps its height whatever stands in its value's place: a figure, a word or a block.
    static let rowHeight = TypeStyle.data.lineHeight

    /// The column of the rows' labels (B17: `.kv` with `--k: 96px`).
    static let keyColumn: CGFloat = 96

    /// Between a row's label and its value (`.kv`: `column-gap: 12px`, `space-3`).
    static let keyGap = SightSpacing.space3

    /// Between two rows (`.kv`: `row-gap: 4px`, `space-1`).
    static let rowGap = SightSpacing.space1

    /// The skeleton in the big number's place (F7, loading: 64 × 20 at `stat`), in proportion at `stat-xl` (34 against
    /// 22).
    static let skeletonValue = CGSize(width: 96, height: 30)

    /// The skeleton in a row's value (F7: a 10 pt line, here as wide as a load average).
    static let skeletonRow = CGSize(width: 64, height: SystemLayout.skeletonLine)

    // MARK: The cores (B17: `section[aria-label="Per-core use"]`)

    /// The card's padding above and below (B17: `padding: 12px 16px`, `space-3`).
    static let cardPaddingDown = SightSpacing.space3

    /// The card's padding across (`space-4`).
    static let cardPaddingAcross = SightSpacing.space4

    /// Between the card's label and its bars (B17: `gap: 8px`).
    static let coresGap = SightSpacing.space2

    /// A core's bar: its well's width at the most (`.core > span`: 20 px). With more cores the bars share the room.
    static let coreBarWidth: CGFloat = 20

    /// A core's bar: its well's height (`.core > span`: 44 px).
    static let coreBarHeight: CGFloat = 44

    /// Between two cores' bars (B17: `gap: 8px`, `space-2`), at the most.
    static let coreGap = SightSpacing.space2

    /// Between a bar and its number (`.core`: `gap: 4px`, `space-1`).
    static let coreLabelGap = SightSpacing.space1

    /// A bar's number (`.core > i`: 10/12, `micro`).
    static let coreLabelHeight = TypeStyle.micro.lineHeight

    /// The corners of a core's well (`.core > span`: 2 px, `radius-xs`).
    static let coreRadius = SightRadius.radiusXs

    /// The least width from one bar to the next at which each bar still has its number under it: two digits of
    /// `micro` and a hair of room. With more cores than fit at this, the bars shrink further and lose their numbers,
    /// which VoiceOver still has (it reads each core's range).
    static let minimumLabelPitch: CGFloat = 14

    /// The bars' area: the well, the gap and the number.
    static let coresAreaHeight = coreBarHeight + coreLabelGap + coreLabelHeight

    /// How wide each core's bar is, how far apart they stand and whether each has its number.
    struct CoreBarSizes: Equatable {
        let width: CGFloat
        let gap: CGFloat
        let showsNumbers: Bool
    }

    /// The sizes of `count` cores' bars in `room`.
    ///
    /// The frame's 20 wide and 8 apart while they fit. Past that the bars and the gaps shrink together, in the frame's
    /// proportion (20 to 8), until they fill the room: a 32-core Mac in the smallest window still draws every core. A
    /// count or a room that is not a size gives the frame's own.
    static func coreBars(count: Int, room: CGFloat) -> CoreBarSizes {
        let frame = CoreBarSizes(width: coreBarWidth, gap: coreGap, showsNumbers: true)
        guard count > 0, room.isFinite, room > 0 else { return frame }
        let needed = CGFloat(count) * coreBarWidth + CGFloat(count - 1) * coreGap
        guard needed > room else { return frame }
        let shrink = room / needed
        let (width, gap) = (coreBarWidth * shrink, coreGap * shrink)
        return CoreBarSizes(width: width, gap: gap, showsNumbers: width + gap >= minimumLabelPitch)
    }

    // MARK: The history (B17: `section[aria-label="CPU history"]`)

    /// Between the card's header, chart and axis (B17: `gap: 6px`, off the scale: `space-2`).
    static let historyGap = SightSpacing.space2

    /// Between the parts of the card's header (B17: `gap: 12px`, `space-3`).
    static let headerGap = SightSpacing.space3

    /// The chart's height (B17: the `svg`'s 96 px).
    static let chartHeight: CGFloat = 96

    /// The column of the chart's value labels, 100%, 50% and 0 (B17: 30 px).
    static let axisWidth: CGFloat = 30

    /// Between the chart and its value labels (B17: `gap: 8px`, `space-2`).
    static let axisGap = SightSpacing.space2

    /// The time labels' height (B17: `t-micro`, 12 px).
    static let timeLabelsHeight = TypeStyle.micro.lineHeight

    /// The chart with its time labels under it: the room a skeleton, or the note of an unavailable source, takes in
    /// their place, so the page does not change size when the values arrive (F7).
    static let chartAreaHeight = chartHeight + historyGap + timeLabelsHeight
}
