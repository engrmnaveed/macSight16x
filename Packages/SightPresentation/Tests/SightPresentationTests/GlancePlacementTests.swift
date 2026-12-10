// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightPresentation
import SightUI
import Testing

/// Where Glance opens (docs/engineering/views.md §6.4): 6 pt under the item's button, centered on it, inside the
/// visible frame of the screen the click came from. Screen coordinates as AppKit gives them: origin at the bottom
/// left of the main display, y up.
struct GlancePlacementTests {
    /// A 1440 × 900 display with a 24 pt menu bar.
    static let main = GlanceScreen(frame: CGRect(x: 0, y: 0, width: 1440, height: 900), visibleFrame: CGRect(
        x: 0,
        y: 0,
        width: 1440,
        height: 876
    ))

    /// A second display to the right of the first, also with a menu bar.
    static let second = GlanceScreen(frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080), visibleFrame: CGRect(
        x: 1440,
        y: 0,
        width: 1920,
        height: 1056
    ))

    /// Glance in M1: 360 wide, the rim around a 56 pt header, a line and a 76 pt strip.
    static let size = CGSize(width: 360, height: 145)

    /// An item 34 pt wide in the menu bar of the main display, the full height of the bar.
    static func item(atX left: CGFloat) -> CGRect {
        CGRect(x: left, y: 876, width: 34, height: 24)
    }

    @Test func `the panel hangs 6 pt under the item, centered on it`() {
        let item = Self.item(atX: 1000)
        let frame = GlancePlacement.frame(size: Self.size, item: item, click: nil, screens: [Self.main])
        #expect(GlancePlacement.gapBelowItem == 6)
        #expect(frame.width == 360 && frame.height == 145)
        #expect(frame.midX == item.midX)
        #expect(frame.maxY == item.minY - 6)
    }

    @Test func `near the right edge Glance stays inside the screen`() {
        let item = Self.item(atX: 1400)
        let frame = GlancePlacement.frame(size: Self.size, item: item, click: CGPoint(x: 1410, y: 890), screens: [
            Self.main,
        ])
        #expect(frame.maxX == 1440)
        #expect(frame.maxY == 870)
    }

    @Test func `near the left edge Glance stays inside the screen`() {
        let item = Self.item(atX: 20)
        let frame = GlancePlacement.frame(size: Self.size, item: item, click: nil, screens: [Self.main])
        #expect(frame.minX == 0)
    }

    /// On macOS 27 the item is mirrored to every display's menu bar; whether a click on a mirror reports the item's
    /// own frame or the main display's is to be verified. When the click is on another screen than the item's
    /// reported frame, Glance opens under the click, on the screen it came from.
    @Test func `a click on a mirrored item opens Glance under the click, on its own screen`() {
        let item = Self.item(atX: 1000)
        let click = CGPoint(x: 3000, y: 1068)
        let frame = GlancePlacement.frame(size: Self.size, item: item, click: click, screens: [Self.main, Self.second])
        #expect(frame.midX == click.x)
        #expect(frame.maxY == Self.second.visibleFrame.maxY - 6)
        #expect(Self.second.visibleFrame.contains(frame))
    }

    @Test func `a click on the item's own screen keeps the item's frame`() {
        let item = Self.item(atX: 1000)
        let click = CGPoint(x: 1010, y: 890)
        let frame = GlancePlacement.frame(size: Self.size, item: item, click: click, screens: [Self.main, Self.second])
        #expect(frame.midX == item.midX)
    }

    /// Opened from VoiceOver or the keyboard there is no click: the pointer may be anywhere, so the item decides.
    @Test func `with no click, the item's frame decides, wherever the pointer is`() {
        let item = Self.item(atX: 1000)
        let frame = GlancePlacement.frame(size: Self.size, item: item, click: nil, screens: [Self.main, Self.second])
        #expect(frame.midX == item.midX)
        #expect(Self.main.visibleFrame.contains(frame))
    }

    /// Glance taller than the room under the bar keeps its top under the bar and is cut at the bottom by the screen,
    /// not pushed up over the menu bar.
    @Test func `the panel never goes above the visible frame`() {
        let item = CGRect(x: 1000, y: 900, width: 34, height: 24)
        let frame = GlancePlacement.frame(size: Self.size, item: item, click: nil, screens: [Self.main])
        #expect(frame.maxY == 876)
    }

    @Test func `with no screen at all, Glance still hangs under the item`() {
        let item = Self.item(atX: 1000)
        let frame = GlancePlacement.frame(size: Self.size, item: item, click: nil, screens: [])
        #expect(frame.midX == item.midX)
        #expect(frame.maxY == item.minY - 6)
    }

    @Test func `the gap is the one Glance's chrome states, A5's 6 pt`() {
        #expect(GlancePlacement.gapBelowItem == GlanceWindow.gapBelowItem)
    }
}
