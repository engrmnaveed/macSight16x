// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Glance's vitals regions laid out against the numbers of the frames A3 and A5 (`docs/design/handoff`).
///
/// From the spec and frames: the popover is 360 wide with a 6 pt rim, so the content is 348; the header is 56, the
/// strip 76, the footer 44, with 1 pt lines between them; a tile is an equal share of the strip (a quarter, with four)
/// with a 1 pt line on its left (not the first). Inside a tile, from the tokens: 8 around (`space-2`; the frame's CSS
/// had 10 across, off
/// the scale), a 12 pt label, 2, a 26 pt value, 2, a 16 pt sparkline. The network tile has its two 16 pt rates as
/// one block, then 2 and a 12 pt sparkline, which fills the strip exactly. Sizes the frame fixes are checked to half
/// a point; sizes text sets, to a point. Font rendering does not move these, so they hold on any Mac and in CI.
@MainActor
struct GlanceGeometryTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func `first run matches A5, region by region`(scheme: ColorScheme) {
        let rects = FrameCheck.rects(of: GlancePreviewContent.firstRun(), scheme: scheme)

        expectRect(rects, "header", left: 0, top: 0, width: 348, height: 56)
        expectRect(rects, "header.meter", left: 12, top: 12, width: 32, height: 32)
        expectRect(rects, "header.status", left: 56, width: 280)
        expectRect(rects, "strip", left: 0, top: 57, width: 348, height: 76)
        // The first-run block: 16 + 18 + 4 + 28 + 12 + 28 + 16 = 122, the frame's off-scale 6 pt gaps taken to the
        // scale steps beside them (the frame's block is 124).
        expectRect(rects, "middle", left: 0, top: 134, width: 348, height: 122, tolerance: 1)
        expectRect(rects, "card.turnOn", left: 12, top: 212, height: 28, tolerance: 1)
        expectRect(rects, "footer", left: 0, top: 257, width: 348, height: 44, tolerance: 1)
        expectRect(rects, "footer.openApp", top: 265, height: 28, right: 340, tolerance: 1)
        #expect(rects["footer.pauseAgents"] == nil, "M1 shows no Pause agents")
        #expect(FrameCheck.size(of: GlancePreviewContent.firstRun(), scheme: scheme) == CGSize(width: 348, height: 301))
    }

    @Test func `the strip has four equal tiles, and nothing runs past a tile`() {
        let rects = FrameCheck.rects(of: GlancePreviewContent.firstRun())
        for index in 0 ..< 4 {
            expectRect(rects, "tile.\(index)", left: 87 * CGFloat(index), top: 57, width: 87, height: 76)
        }
        // CPU: no line on its left.
        expectRect(rects, "tile.0.label", left: 8, top: 65, height: 12)
        expectRect(rects, "tile.0.value", left: 8, top: 79, height: 26)
        expectRect(rects, "tile.0.sparkline", left: 8, top: 107, width: 71, height: 16)
        // Memory and battery: a 1 pt line on the left, then the same insets.
        expectRect(rects, "tile.1.sparkline", left: 96, top: 107, width: 70, height: 16)
        expectRect(rects, "tile.3.sparkline", left: 270, top: 107, width: 70, height: 16)
        // Network: received over sent as one block, then a shorter line that ends 8 pt above the strip's foot.
        expectRect(rects, "tile.2.label", left: 183, top: 65, height: 12)
        expectRect(rects, "tile.2.received", left: 183, top: 79, height: 16)
        expectRect(rects, "tile.2.sent", left: 183, top: 95, height: 16)
        expectRect(rects, "tile.2.sparkline", left: 183, top: 113, width: 70, height: 12)
        for index in 0 ..< 4 {
            let tile = rects["tile.\(index)"] ?? .zero
            for part in ["label", "value", "received", "sent", "sparkline"] {
                guard let rect = rects["tile.\(index).\(part)"] else { continue }
                #expect(rect.maxY <= tile.maxY - 8 + 0.5, "tile.\(index).\(part) runs into the bottom padding")
            }
        }
    }

    @Test func `calm has A3's header with its second line, and only Open 16x Sight in the footer`() {
        let rects = FrameCheck.rects(of: GlancePreviewContent.calm())
        expectRect(rects, "header", left: 0, top: 0, width: 348, height: 56)
        expectRect(rects, "strip", left: 0, top: 57, width: 348, height: 76)
        expectRect(rects, "footer.openApp", height: 28, right: 340, tolerance: 1)
        #expect(rects["footer.pauseAgents"] == nil)
    }

    /// The actors are M2's: without a middle region, header, strip and footer meet, with one line between each.
    @Test func `with nothing in the middle, the strip meets the footer`() {
        let rects = FrameCheck.rects(of: GlancePreviewContent.calm())
        #expect(rects["middle"] == nil)
        expectRect(rects, "footer", left: 0, top: 134, width: 348, height: 44)
        #expect(FrameCheck.size(of: GlancePreviewContent.calm()) == CGSize(width: 348, height: 178))
    }

    /// A control with nothing to do is not shown (a lead's ruling on M1-10): without "Turn on" the first-run block
    /// is left out, and without "Open 16x Sight" the footer, each with its line. No empty band is left.
    @Test func `without callbacks there is no first-run block and no footer`() {
        let view = GlanceVitalsView(firstRun: GlanceSamples.firstRun)
        let rects = FrameCheck.rects(of: view)
        expectRect(rects, "header", left: 0, top: 0, width: 348, height: 56)
        expectRect(rects, "strip", left: 0, top: 57, width: 348, height: 76)
        for absent in ["middle", "card.turnOn", "footer", "footer.openApp", "footer.pauseAgents"] {
            #expect(rects[absent] == nil, "\(absent) is drawn")
        }
        #expect(FrameCheck.size(of: view) == CGSize(width: 348, height: 133))
        // With only "Turn on", the block and no footer; with only "Open 16x Sight", the footer and no block.
        let block = FrameCheck.rects(of: GlanceVitalsView(firstRun: GlanceSamples.firstRun, onTurnOn: {}))
        #expect(block["middle"] != nil && block["footer"] == nil)
        #expect(FrameCheck.size(of: GlanceVitalsView(firstRun: GlanceSamples.firstRun, onTurnOn: {})).height == 256)
        let open = FrameCheck.rects(of: GlanceVitalsView(firstRun: GlanceSamples.firstRun, onOpenApp: {}))
        #expect(open["middle"] == nil)
        expectRect(open, "footer", top: 134, height: 44)
        expectRect(open, "footer.openApp", height: 28, right: 340, tolerance: 1)
    }

    /// Three tiles share the strip in three equal columns, each with its 1 pt line inside: no empty fourth column.
    @Test func `fewer tiles share the strip equally`() {
        let model = GlanceVitalsModel(
            status: GlanceSamples.firstRunStatus,
            meter: GlanceSamples.firstRunMeter,
            tiles: Array(GlanceSamples.tiles.prefix(3)),
            now: GlanceSamples.now
        )
        let rects = FrameCheck.rects(of: GlanceVitalsView(model: model, onOpenApp: {}, accessory: { EmptyView() }))
        for index in 0 ..< 3 {
            expectRect(rects, "tile.\(index)", left: 116 * CGFloat(index), top: 57, width: 116, height: 76)
        }
        #expect(rects["tile.3"] == nil)
        expectRect(rects, "tile.2.sparkline", left: 241, width: 99, height: 12)
    }

    /// The strip's scroll view is exactly as high as the tiles and cuts what is drawn past them, so the ring that the
    /// system draws around this shape has 4 on every side. That it is whole on screen is for a person with full
    /// keyboard access.
    @Test func `a tile's focus ring is drawn around a shape inside the tile`() {
        let tile = CGRect(x: 0, y: 0, width: 87, height: 76)
        let ring = GlanceVitalsTileView.focusShape.path(in: tile).boundingRect
        #expect(ring == tile.insetBy(dx: SightSpacing.space1, dy: SightSpacing.space1))
    }

    /// The mode control and "Pause agents" are M3's; the view only has their places (A3).
    @Test func `the control slots take A3's places when they are filled`() {
        let view = GlanceVitalsView(
            model: GlanceSamples.calm,
            onPauseAgents: {},
            onOpenApp: {},
            accessory: { Color.clear.frame(width: 64, height: 28).frameProbe("test.accessory") }
        )
        let rects = FrameCheck.rects(of: view)
        expectRect(rects, "test.accessory", top: 14, width: 64, height: 28, right: 336)
        expectRect(rects, "header.status", left: 56, width: 204)
        expectRect(rects, "footer.pauseAgents", left: 8, height: 28, tolerance: 1)
    }

    @Test func `a state without a value keeps the value's line, so the tile does not move`() {
        let rects = FrameCheck.rects(of: GlancePreviewContent.states())
        expectRect(rects, "tile.0.value", left: 8, top: 79, height: 26) // not read yet
        expectRect(rects, "tile.1.value", left: 96, top: 79, height: 26) // no reading
        expectRect(rects, "tile.3.value", left: 270, top: 79, height: 26) // unavailable
        expectRect(rects, "tile.0.sparkline", top: 107, height: 16)
        expectRect(rects, "strip", top: 57, height: 76)
    }
}
