// SPDX-License-Identifier: Apache-2.0

import CoreGraphics

/// Sizes of the Glance popover that the screen spec states, and what follows from them (`screen-spec.md` A3, A5).
///
/// Everything else in Glance is a design-system token. A size that only the frames' CSS had, off the spacing
/// scale, was snapped to the scale (lead's ruling on M1-11); each such difference is listed in
/// `docs/engineering/views.md` §6.
enum GlanceLayout {
    /// The glass rim around the solid content (`design-outcome.md` §3). `GlanceChrome` draws it (M1-10).
    static let rim: CGFloat = 6

    /// The space between the bottom of the menu bar item and the top of Glance (A5: the frame's 6 px).
    static let gapBelowItem: CGFloat = 6

    /// The width of the solid content: the popover (`size-popover`, 360, A3) less its rim on each side.
    static var contentWidth: CGFloat {
        SightSize.sizePopover - 2 * rim
    }

    /// The corner radius of the solid content: concentric with the popover's (`design-outcome.md` §4).
    static var contentRadius: CGFloat {
        SightRadius.radiusXl - rim
    }

    /// The header region (A3 §1: 56 px).
    static let headerHeight: CGFloat = 56

    /// The vitals strip (A3 §2: 76 px).
    static let stripHeight: CGFloat = 76

    /// The footer region (A3 §5: 44 px).
    static let footerHeight: CGFloat = 44

    /// The line for a newer version of Sight, over the footer (no frame draws it: a row, `size-row`).
    static let updateHeight = SightSize.sizeRow

    /// A tile's sparkline (A3: `.spk`, 16 px).
    static let sparklineHeight: CGFloat = 16

    /// The network tile's sparkline, shorter to make room for two rates (A3: 12 px).
    static let networkSparklineHeight: CGFloat = 12

    /// The line height of each rate in the network tile. The two rates are one block with no gap, so the tile's
    /// content fills the strip exactly: 8 + 12 + 2 + 2 × 16 + 2 + 12 + 8 = 76 (lead's ruling on M1-11).
    static let networkLineHeight: CGFloat = 16

    /// The block drawn in a value's place before anything has been read (F1's skeleton: 10 px tall).
    static let placeholderBlock = CGSize(width: 36, height: 10)

    /// The size the header meter is drawn at, as a multiple of the menu bar glyph (`size-bar-glyph`): 32 pt (A3).
    static let headerMeterMultiple: CGFloat = 2
}
