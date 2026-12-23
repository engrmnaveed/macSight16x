// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightUI

/// A display as Glance's placement needs it: its whole frame, and the part not taken by the menu bar or the Dock.
/// Screen coordinates as AppKit gives them: origin at the bottom left of the main display, y up.
public struct GlanceScreen: Sendable, Equatable {
    /// The whole display.
    public let frame: CGRect

    /// The part of it windows may use.
    public let visibleFrame: CGRect

    /// Describes a display.
    public init(frame: CGRect, visibleFrame: CGRect) {
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

/// Where Glance opens: `gapBelowItem` under the menu bar item's button, centered on it, inside the visible frame of
/// the display the click came from (docs/engineering/views.md §6.4).
public enum GlancePlacement {
    /// The space between the bottom of the item and the top of Glance: A5's 6 pt.
    public static let gapBelowItem = GlanceWindow.gapBelowItem

    /// Glance's frame in screen coordinates.
    ///
    /// - Parameters:
    ///   - size: Glance's size.
    ///   - item: The item's button, in screen coordinates, as its window reports it.
    ///   - click: Where the click that opened Glance was, or `nil` when it was opened from VoiceOver or the keyboard,
    ///     when the pointer may be anywhere.
    ///   - screens: The displays.
    ///
    /// On macOS 27 the item is shown in every display's menu bar. When the click is on another display than the one
    /// the item's frame is on, as a click on a copy of the item would be if the item reports one frame for all of
    /// them, Glance opens under the click, at the top of that display's visible frame. Glance never goes above the
    /// visible frame, and stays inside it from left to right.
    public static func frame(size: CGSize, item: CGRect, click: CGPoint?, screens: [GlanceScreen]) -> CGRect {
        let (anchor, screen) = anchor(item: item, click: click, screens: screens)
        var top = anchor.minY - gapBelowItem
        var left = anchor.midX - size.width / 2
        if let visible = screen?.visibleFrame {
            top = min(top, visible.maxY)
            left = max(visible.minX, min(left, visible.maxX - size.width))
        }
        return CGRect(x: left, y: top - size.height, width: size.width, height: size.height)
    }

    /// The tallest Glance can be where it opens: from its top edge to the bottom of the display's visible frame, or
    /// `nil` with no display to measure. A dropdown taller than that scrolls its middle, so its footer stays in reach
    /// on a small display (views.md §6.11). The parameters are those of `frame(size:item:click:screens:)`.
    public static func room(item: CGRect, click: CGPoint?, screens: [GlanceScreen]) -> CGFloat? {
        guard let visible = anchor(item: item, click: click, screens: screens).screen?.visibleFrame else { return nil }
        let top = frame(size: .zero, item: item, click: click, screens: screens).maxY
        return max(top - visible.minY, 0)
    }

    /// Glance's frame once its content's height has changed while it is open: it hangs from the same top edge, between
    /// the same sides, and only its bottom edge moves. The height is rounded up to a whole point, so the last row is
    /// never cut.
    public static func resized(_ frame: CGRect, toHeight height: CGFloat) -> CGRect {
        let height = height.rounded(.up)
        return CGRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height)
    }

    /// Glance's frame while the hold prompt is up: beside the prompt, its top edge where it is. The two hang from the
    /// same item, and the prompt never moves, since a click may be on its way to it (views.md §12.14).
    ///
    /// The left side comes first, then the right one, whichever has the room. On a display with room on neither Glance
    /// takes the side with more, inside the visible frame, and what they share is the prompt's: it is a level higher.
    ///
    /// - Parameters:
    ///   - prompt: The prompt's window, or `nil` while none is up.
    ///   - glance: Where Glance is, or would open.
    ///   - screens: The displays.
    public static func beside(_ prompt: CGRect?, _ glance: CGRect, screens: [GlanceScreen]) -> CGRect {
        let gap = gapBelowItem
        guard let prompt,
              let screen = screens.first(where: { $0.frame.contains(CGPoint(x: glance.midX, y: glance.midY)) }),
              screen.frame.intersects(prompt),
              glance.minX < prompt.maxX + gap, glance.maxX > prompt.minX - gap
        else { return glance }
        let visible = screen.visibleFrame
        var frame = glance
        if prompt.minX - gap - glance.width >= visible.minX {
            frame.origin.x = prompt.minX - gap - glance.width
        } else if prompt.maxX + gap + glance.width <= visible.maxX {
            frame.origin.x = prompt.maxX + gap
        } else if prompt.minX - visible.minX > visible.maxX - prompt.maxX {
            frame.origin.x = visible.minX
        } else {
            frame.origin.x = visible.maxX - glance.width
        }
        return frame
    }

    /// What Glance hangs from, and the display it is on: the item, or the click when it was on another display.
    private static func anchor(
        item: CGRect,
        click: CGPoint?,
        screens: [GlanceScreen]
    ) -> (rect: CGRect, screen: GlanceScreen?) {
        // The display the item is on: the one holding its middle, else the one below or above it, else the first.
        let itemScreen = screens.first { $0.frame.contains(CGPoint(x: item.midX, y: item.midY)) }
            ?? screens.first { $0.frame.minX <= item.midX && item.midX < $0.frame.maxX }
            ?? screens.first
        let clickScreen = click.flatMap { point in screens.first { $0.frame.contains(point) } }
        if let click, let clickScreen, clickScreen != itemScreen {
            return (CGRect(x: click.x, y: clickScreen.visibleFrame.maxY, width: 0, height: 0), clickScreen)
        }
        return (item, itemScreen)
    }
}
