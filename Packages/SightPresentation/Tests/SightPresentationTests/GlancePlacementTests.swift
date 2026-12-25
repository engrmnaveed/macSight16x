// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightPresentation
import SightUI
import Testing

/// Where Glance opens (docs/engineering/views.md §6.4): 6 pt under the item's button, centered on it, inside the
/// visible frame of the screen the click came from. Screen coordinates as AppKit gives them: origin at the bottom
/// left of the main display, y up.
@Suite(.hangCeiling)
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

    // MARK: While it is open (views.md §6.11)

    /// The strip gives way to a dropdown and comes back: the top edge and the sides stay where they are.
    @Test func `a change of height moves only the bottom edge`() {
        let item = Self.item(atX: 1400)
        let strip = GlancePlacement.frame(
            size: CGSize(width: 360, height: 190),
            item: item,
            click: nil,
            screens: [Self.main]
        )
        let dropdown = GlancePlacement.resized(strip, toHeight: 614)
        #expect(dropdown.maxY == strip.maxY && dropdown.minX == strip.minX && dropdown.maxX == strip.maxX)
        #expect(dropdown.height == 614)
        #expect(GlancePlacement.resized(dropdown, toHeight: 190) == strip)
    }

    /// A height between two points is rounded up, so nothing is cut and the frame is the same at the next look.
    @Test func `a height is a whole number of points`() {
        let frame = CGRect(x: 100, y: 300, width: 360, height: 190)
        let resized = GlancePlacement.resized(frame, toHeight: 563.25)
        #expect(resized.height == 564 && resized.maxY == 490)
        #expect(GlancePlacement.resized(resized, toHeight: 563.25) == resized)
    }

    /// The room is from Glance's top to the bottom of the visible frame, which the Dock may raise.
    @Test func `the room under the item ends at the bottom of the visible frame`() throws {
        let item = Self.item(atX: 1000)
        #expect(GlancePlacement.room(item: item, click: nil, screens: [Self.main]) == 870)
        let small = GlanceScreen(
            frame: CGRect(x: 0, y: 0, width: 1024, height: 640),
            visibleFrame: CGRect(x: 0, y: 70, width: 1024, height: 546)
        )
        let itemOnSmall = CGRect(x: 700, y: 616, width: 34, height: 24)
        let room = try #require(GlancePlacement.room(item: itemOnSmall, click: nil, screens: [small]))
        #expect(room == 540)
        // As tall as the room, Glance ends at the bottom of the visible frame and not under the Dock.
        let frame = GlancePlacement.frame(
            size: CGSize(width: 360, height: room),
            item: itemOnSmall,
            click: nil,
            screens: [small]
        )
        #expect(frame.minY == small.visibleFrame.minY)
    }

    /// Opened under a click on another display, the room is that display's.
    @Test func `the room is that of the display Glance opens on`() {
        let item = Self.item(atX: 1000)
        let click = CGPoint(x: 3000, y: 1068)
        #expect(GlancePlacement.room(item: item, click: click, screens: [Self.main, Self.second]) == 1050)
        #expect(GlancePlacement.room(item: item, click: nil, screens: [Self.main, Self.second]) == 870)
        #expect(GlancePlacement.room(item: item, click: nil, screens: []) == nil)
    }

    @Test func `the gap is the one Glance's chrome states, A5's 6 pt`() {
        #expect(GlancePlacement.gapBelowItem == GlanceWindow.gapBelowItem)
    }
}
