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
        // The display the item is on: the one holding its middle, else the one below or above it, else the first.
        let itemScreen = screens.first { $0.frame.contains(CGPoint(x: item.midX, y: item.midY)) }
            ?? screens.first { $0.frame.minX <= item.midX && item.midX < $0.frame.maxX }
            ?? screens.first
        let clickScreen = click.flatMap { point in screens.first { $0.frame.contains(point) } }
        let anchor: CGRect
        let screen: GlanceScreen?
        if let click, let clickScreen, clickScreen != itemScreen {
            anchor = CGRect(x: click.x, y: clickScreen.visibleFrame.maxY, width: 0, height: 0)
            screen = clickScreen
        } else {
            anchor = item
            screen = itemScreen
        }
        var top = anchor.minY - gapBelowItem
        var left = anchor.midX - size.width / 2
        if let visible = screen?.visibleFrame {
            top = min(top, visible.maxY)
            left = max(visible.minX, min(left, visible.maxX - size.width))
        }
        return CGRect(x: left, y: top - size.height, width: size.width, height: size.height)
    }
}
