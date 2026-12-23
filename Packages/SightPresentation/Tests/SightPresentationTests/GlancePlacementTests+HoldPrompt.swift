// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightPresentation
import Testing

/// Glance and the hold prompt hang from the same item. While the prompt is up Glance stands beside it, and the prompt
/// never moves (docs/engineering/views.md §12.14).
extension GlancePlacementTests {
    /// The prompt under an item, as `HoldPlacement` puts it.
    private static func prompt(under item: CGRect, on screens: [GlanceScreen]) -> CGRect {
        HoldPlacement.frame(size: HoldPlacementTests.size, item: item, active: nil, screens: screens)
    }

    /// Glance for an item, beside the prompt that hangs from the same one.
    private static func glance(
        for item: CGRect,
        click: CGPoint? = nil,
        on screens: [GlanceScreen] = [main]
    ) -> (glance: CGRect, prompt: CGRect) {
        let prompt = prompt(under: item, on: screens)
        let own = GlancePlacement.frame(size: size, item: item, click: click, screens: screens)
        return (GlancePlacement.beside(prompt, own, screens: screens), prompt)
    }

    @Test func `with no prompt Glance stands where it would`() {
        let own = GlancePlacement.frame(size: Self.size, item: Self.item(atX: 1000), click: nil, screens: [Self.main])
        #expect(GlancePlacement.beside(nil, own, screens: [Self.main]) == own)
    }

    @Test func `it stands left of the prompt, its top edge where it would be`() {
        let (glance, prompt) = Self.glance(for: Self.item(atX: 1000))
        #expect(glance.maxX == prompt.minX - 6)
        #expect(glance.maxY == prompt.maxY)
        #expect(glance.size == Self.size)
    }

    @Test func `with no room on the left it stands right of it`() {
        let (glance, prompt) = Self.glance(for: Self.item(atX: 300))
        #expect(prompt.minX < 366)
        #expect(glance.minX == prompt.maxX + 6)
        #expect(glance.maxY == prompt.maxY)
    }

    /// A click on another display's copy of the item opens Glance there, with nothing of the prompt near it.
    @Test func `a Glance that is clear of the prompt is not moved`() {
        let screens = [Self.main, Self.second]
        let click = CGPoint(x: 3000, y: 1068)
        let (glance, _) = Self.glance(for: Self.item(atX: 1000), click: click, on: screens)
        #expect(glance.midX == click.x)
        let far = CGRect(x: 1300, y: 500, width: 100, height: 300)
        let prompt = CGRect(x: 97, y: 450, width: 440, height: 420)
        #expect(GlancePlacement.beside(prompt, far, screens: screens) == far)
    }

    /// Wherever the item is, on a display with room for both and the gaps beside them.
    @Test func `on a display with room it never covers any of the prompt`() {
        for left in stride(from: CGFloat(0), through: 1406, by: 1) {
            let (glance, prompt) = Self.glance(for: Self.item(atX: left))
            #expect(!glance.intersects(prompt), "\(left)")
            #expect(glance.minX >= 0 && glance.maxX <= 1440, "\(left)")
        }
    }

    /// The prompt is one level higher then, so Glance goes under it and covers no answer.
    @Test func `with room on neither side it takes the side with more, inside the display`() {
        let small = GlanceScreen(
            frame: CGRect(x: 0, y: 0, width: 1024, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 1024, height: 876)
        )
        #expect(Self.glance(for: Self.item(atX: 520), on: [small]).glance.minX == 0)
        #expect(Self.glance(for: Self.item(atX: 480), on: [small]).glance.maxX == 1024)
    }
}
