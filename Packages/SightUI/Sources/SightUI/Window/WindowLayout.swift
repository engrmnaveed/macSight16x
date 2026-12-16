// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Sizes of the main window that the screen spec and the frames state, and what follows from them (screen-spec B;
/// the frames' `.win`, `.side`, `.nav`, `.tbar`, `.view` and `.seg`).
///
/// Everything else in the window is a design-system token. A size only the frames' CSS had, off the spacing scale, is
/// snapped to the scale, as in Glance; each such difference is listed in `docs/engineering/views.md` §7.
public enum WindowLayout {
    // MARK: The window

    /// The size the window first opens at (screen-spec B: 1180 × 760).
    public static let firstSize = CGSize(width: 1180, height: 760)

    /// The smallest the window can be made: the spec's 960 wide, and 600 tall, which fits two rows of System's panels
    /// (a proposal for design, accepted by the lead on M1-13).
    public static let minimumSize = CGSize(width: 960, height: 600)

    /// The first size on a screen with less room than it: the screen's room, never below the minimum.
    public static func firstSize(fitting visible: CGSize) -> CGSize {
        CGSize(
            width: max(min(firstSize.width, visible.width), minimumSize.width),
            height: max(min(firstSize.height, visible.height), minimumSize.height)
        )
    }

    // MARK: The sidebar

    /// The sidebar's width (`size-sidebar`).
    public static let sidebarWidth = SightSize.sizeSidebar

    /// A row in the sidebar (`.nav`: 30 px). Rows sit 2 apart (`space-0.5`) in the frame; in the native list the
    /// system spaces them.
    static let sidebarRowHeight: CGFloat = 30

    /// The symbol's box in a sidebar row (`svg.ic`: 16 px).
    static let sidebarSymbolSide: CGFloat = 16

    // MARK: The toolbar

    /// The toolbar's height (`.tbar`: 52 px, its hairline included). Where the system draws the toolbar, its height
    /// is the system's (views.md §7, **Verify**).
    public static let toolbarHeight: CGFloat = 52

    /// Before the toolbar's first item (`.tbar`: 20 px, `space-5`).
    static let toolbarLeading = SightSpacing.space5

    /// After its last item (`.tbar`: 16 px, `space-4`).
    static let toolbarTrailing = SightSpacing.space4

    /// Between items (`.tbar`: 10 px, off the scale: `space-2`).
    static let toolbarSpacing = SightSpacing.space2

    // MARK: The content

    /// The space around a section's content (`.view`: 20 above and below, `space-5`, the window content edge padding;
    /// 24 at the sides, `space-6`). A section applies it; one that runs to the edges (B10) does not.
    public static let contentInsets = EdgeInsets(
        top: SightSpacing.space5,
        leading: SightSpacing.space6,
        bottom: SightSpacing.space5,
        trailing: SightSpacing.space6
    )

    /// The area right of the sidebar and under the toolbar, for a window of a size.
    public static func detailSize(window: CGSize) -> CGSize {
        CGSize(width: window.width - sidebarWidth, height: window.height - toolbarHeight)
    }

    /// The width inside the content's insets, for a window of a width: what System's grid divides into columns.
    public static func contentWidth(window width: CGFloat) -> CGFloat {
        width - sidebarWidth - contentInsets.leading - contentInsets.trailing
    }

    // MARK: Segmented controls (`.seg`)

    /// The control's height: a segment, the inset around it and the border (`.seg`: 34 px).
    static let segmentedHeight: CGFloat = 34

    /// A disabled segment's opacity (`.seg>[disabled]`, 0.45; F2, Empty).
    static let disabledSegmentOpacity: Double = 0.45

    /// A segment's height: the least click target (`size-hit`).
    static let segmentHeight = SightSize.sizeHit

    /// Between the control's border and its segments, and between two segments (`.seg`: 2 px, `space-0.5`).
    static let segmentInset = SightSpacing.space0_5

    /// A segment's padding across (`.seg > button`: 10 px, off the scale: `space-2`).
    static let segmentPadding = SightSpacing.space2

    /// Between a segment's glyph and its label (`.seg > button`: 6 px, off the scale: `space-1`).
    static let segmentGlyphSpacing = SightSpacing.space1

    /// The control's corners (`radius-md`).
    static let segmentedRadius = SightRadius.radiusMd

    /// A segment's corners: concentric with the control's (8 − 2; `design-outcome.md` §4).
    static let segmentRadius = SightRadius.radiusMd - SightSpacing.space0_5

    /// The depth glyph's side: four cells of 2 with 1 between (`.m16.dg`), as wide as the 1× cell and the 4× glyph
    /// (`.m1`, `.m4`: 11 px).
    static let depthGlyphSide: CGFloat = 11
}
