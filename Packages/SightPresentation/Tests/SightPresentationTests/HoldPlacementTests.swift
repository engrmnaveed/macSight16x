// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightPresentation
import Testing

/// Where the hold prompt's panel stands (`docs/engineering/views.md` §12.12), on the displays `GlancePlacementTests`
/// has.
@Suite(.hangCeiling)
struct HoldPlacementTests {
    static let main = GlancePlacementTests.main
    static let second = GlancePlacementTests.second

    /// C1's width.
    static let size = CGSize(width: 440, height: 420)

    static func frame(
        item: CGRect?,
        active: GlanceScreen? = nil,
        screens: [GlanceScreen] = [main, second],
        height: CGFloat = 420
    ) -> CGRect {
        HoldPlacement.frame(
            size: CGSize(width: size.width, height: height), item: item, active: active, screens: screens
        )
    }

    @Test func `it hangs under the item on the item's display, wherever the person works`() {
        let item = GlancePlacementTests.item(atX: 700)
        for active in [nil, Self.main, Self.second] {
            let frame = Self.frame(item: item, active: active)
            #expect(frame.size == Self.size)
            #expect(frame.midX == item.midX)
            #expect(frame.maxY == item.minY - 6)
        }
        let onSecond = CGRect(x: 3300, y: 1056, width: 34, height: 24)
        let frame = Self.frame(item: onSecond, active: Self.main)
        #expect(frame.maxX == Self.second.visibleFrame.maxX)
        #expect(frame.maxY == onSecond.minY - 6)
    }

    /// The item's button is off every display where macOS had no room for it, and is not given where the menu bar is
    /// hidden.
    @Test(arguments: [nil, CGRect(x: -4000, y: 876, width: 34, height: 24)] as [CGRect?])
    func `with no item to be seen it stands at the top right of the display the person works on`(_ item: CGRect?) {
        for screen in [Self.main, Self.second] {
            let frame = Self.frame(item: item, active: screen)
            #expect(frame.size == Self.size)
            #expect(frame.maxX == screen.visibleFrame.maxX - 6)
            #expect(frame.maxY == screen.visibleFrame.maxY - 6)
        }
        #expect(Self.frame(item: item) == Self.frame(item: item, active: Self.main))
    }

    /// Its top edge is the fixed one, so opening the details moves no answer.
    @Test func `a panel that grows does so downward`() {
        let item = GlancePlacementTests.item(atX: 700)
        for item in [item, nil] {
            let closed = Self.frame(item: item)
            let open = Self.frame(item: item, height: 640)
            #expect(open.maxY == closed.maxY)
            #expect(open.minX == closed.minX)
        }
    }

    @Test func `on a display narrower than the panel it keeps its left edge in, and with no display it has a frame`() {
        let narrow = GlanceScreen(
            frame: CGRect(x: 0, y: 0, width: 400, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 400, height: 876)
        )
        #expect(Self.frame(item: nil, screens: [narrow]).minX == 0)
        #expect(Self.frame(item: nil, screens: []) == CGRect(origin: .zero, size: Self.size))
    }
}
