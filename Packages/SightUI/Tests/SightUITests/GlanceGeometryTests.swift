// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Glance's vitals regions laid out against the numbers of the frames A3 and A5 (`docs/design/handoff`).
///
/// Every number below is read off the frame: the popover is 360 wide with a 6 pt rim, so the content is 348; the
/// header is 56, the strip 76, the footer 44, with 1 pt lines between them; a tile is a quarter of the strip with a
/// 1 pt line on its left (not the first), 8 pt above and 10 pt across inside, then a 12 pt label, 2, a 26 pt value,
/// 2, a 16 pt sparkline. The network tile has two 16 pt lines and a 12 pt sparkline. Sizes the frame fixes are
/// checked to half a point; sizes text sets, to a point. Font rendering does not move these, so they hold on any
/// Mac and in CI.
@MainActor
struct GlanceGeometryTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func `first run matches A5, region by region`(scheme: ColorScheme) {
        let rects = FrameCheck.rects(of: GlancePreviewContent.firstRun(), scheme: scheme)

        expectRect(rects, "header", left: 0, top: 0, width: 348, height: 56)
        expectRect(rects, "header.meter", left: 12, top: 12, width: 32, height: 32)
        expectRect(rects, "header.status", left: 56, width: 280)
        expectRect(rects, "strip", left: 0, top: 57, width: 348, height: 76)
        expectRect(rects, "middle", left: 0, top: 134, width: 348, height: 124, tolerance: 1)
        expectRect(rects, "card.turnOn", left: 12, top: 214, height: 28, tolerance: 1)
        expectRect(rects, "footer", left: 0, top: 259, width: 348, height: 44, tolerance: 1)
        expectRect(rects, "footer.openApp", top: 267, height: 28, right: 340, tolerance: 1)
        #expect(rects["footer.pauseAgents"] == nil, "first run has no Pause agents")
        #expect(FrameCheck.size(of: GlancePreviewContent.firstRun(), scheme: scheme) == CGSize(width: 348, height: 303))
    }

    @Test func `the strip has four equal tiles with the frame's insets`() {
        let rects = FrameCheck.rects(of: GlancePreviewContent.firstRun())
        for index in 0 ..< 4 {
            expectRect(rects, "tile.\(index)", left: 87 * CGFloat(index), top: 57, width: 87, height: 76)
        }
        // CPU: no line on its left.
        expectRect(rects, "tile.0.label", left: 10, top: 65, height: 12)
        expectRect(rects, "tile.0.value", left: 10, top: 79, height: 26)
        expectRect(rects, "tile.0.sparkline", left: 10, top: 107, width: 67, height: 16)
        // Memory and battery: a 1 pt line on the left, then the same insets.
        expectRect(rects, "tile.1.sparkline", left: 98, top: 107, width: 66, height: 16)
        expectRect(rects, "tile.3.sparkline", left: 272, top: 107, width: 66, height: 16)
        // Network: received over sent, then a shorter line.
        expectRect(rects, "tile.2.label", left: 185, top: 65, height: 12)
        expectRect(rects, "tile.2.received", left: 185, top: 79, height: 16)
        expectRect(rects, "tile.2.sent", left: 185, top: 97, height: 16)
        expectRect(rects, "tile.2.sparkline", left: 185, top: 115, width: 66, height: 12)
    }

    @Test func `calm keeps the vitals regions of A3, with the mode pill and Pause agents`() {
        let rects = FrameCheck.rects(of: GlancePreviewContent.calm())
        expectRect(rects, "header", left: 0, top: 0, width: 348, height: 56)
        expectRect(rects, "strip", left: 0, top: 57, width: 348, height: 76)
        expectRect(rects, "footer.pauseAgents", left: 8, height: 28, tolerance: 1)
        expectRect(rects, "footer.openApp", height: 28, right: 340, tolerance: 1)
    }

    @Test func `a state without a value keeps the value's line, so the tile does not move`() {
        let rects = FrameCheck.rects(of: GlancePreviewContent.states())
        expectRect(rects, "tile.0.value", left: 10, top: 79, height: 26) // not read yet
        expectRect(rects, "tile.1.value", left: 98, top: 79, height: 26) // no reading
        expectRect(rects, "tile.3.value", left: 272, top: 79, height: 26) // unavailable
        expectRect(rects, "tile.0.sparkline", top: 107, height: 16)
        expectRect(rects, "strip", top: 57, height: 76)
    }
}
