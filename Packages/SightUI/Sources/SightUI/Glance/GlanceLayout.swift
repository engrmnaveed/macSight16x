// SPDX-License-Identifier: Apache-2.0

import CoreGraphics

/// Layout facts of the Glance popover that are not design-system tokens, read off the frames A3 and A5 and
/// `screen-spec.md` A3. Each is a size of this one screen, not a value other screens should reuse; the derived
/// ones say what they are derived from (`design-outcome.md` §4).
enum GlanceLayout {
    /// The glass rim around the solid content (`design-outcome.md` §3). The window draws it (M1-10).
    static let rim: CGFloat = 6

    /// The width of the solid content: the popover less its rim on each side.
    static var contentWidth: CGFloat {
        SightSize.sizePopover - 2 * rim
    }

    /// The corner radius of the solid content: concentric with the popover's (`design-outcome.md` §4).
    static var contentRadius: CGFloat {
        SightRadius.radiusXl - rim
    }

    /// The header region (A3 §1).
    static let headerHeight: CGFloat = 56

    /// The vitals strip (A3 §2).
    static let stripHeight: CGFloat = 76

    /// The footer region (A3 §5).
    static let footerHeight: CGFloat = 44

    /// A tile's inner margin across. The frame's 10 is off the spacing scale.
    static let tilePaddingAcross: CGFloat = 10

    /// A tile's sparkline height.
    static let sparklineHeight: CGFloat = 16

    /// The network tile's sparkline height, shorter to make room for two lines.
    static let networkSparklineHeight: CGFloat = 12

    /// The network tile's line height for each rate, tighter than `body-strong`'s 18 so both fit.
    static let networkLineHeight: CGFloat = 16

    /// The space between the lines of the first-run block, and above its button.
    static let cardSpacing: CGFloat = 6

    /// The block drawn in a value's place before anything has been read (F1's skeleton).
    static let placeholderBlock = CGSize(width: 36, height: 10)

    /// The size the header meter is drawn at, as a multiple of the menu bar glyph (`size-bar-glyph`): 32 pt.
    static let headerMeterMultiple: CGFloat = 2
}
