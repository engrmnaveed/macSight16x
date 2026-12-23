// SPDX-License-Identifier: Apache-2.0

import CoreGraphics

/// Where the hold prompt's panel stands: under the menu bar item, as Glance does, or at the top right of a display when
/// the item cannot be seen (C1, `docs/engineering/views.md` §12.12).
public enum HoldPlacement {
    /// The panel's frame in screen coordinates.
    ///
    /// - Parameters:
    ///   - size: The panel's size.
    ///   - item: The item's button, in screen coordinates, or `nil` when it cannot be seen: macOS had no room for it,
    ///     or the menu bar is hidden.
    ///   - active: The display the person works on, for a panel with no item to stand under. The first one otherwise.
    ///   - screens: The displays.
    ///
    /// The top edge is the fixed one: a panel that grows does so downward, and never goes above the visible frame.
    public static func frame(size: CGSize, item: CGRect?, active: GlanceScreen?, screens: [GlanceScreen]) -> CGRect {
        if let item, screens.contains(where: { $0.frame.contains(CGPoint(x: item.midX, y: item.midY)) }) {
            return GlancePlacement.frame(size: size, item: item, click: nil, screens: screens)
        }
        guard let visible = (active ?? screens.first)?.visibleFrame else { return CGRect(origin: .zero, size: size) }
        let gap = GlancePlacement.gapBelowItem
        return CGRect(
            x: max(visible.minX, visible.maxX - gap - size.width),
            y: visible.maxY - gap - size.height,
            width: size.width,
            height: size.height
        )
    }
}
