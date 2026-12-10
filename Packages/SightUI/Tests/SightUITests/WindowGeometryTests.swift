// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The main window's parts measured against the frames' numbers (B16, B17, X2: `.seg`, `.nav`, `.tbar`, `.view`), in
/// light and dark, with Increase Contrast and without (docs/engineering/views.md §5.1, §7).
///
/// Sizes the frames fix are checked to half a point; sizes that text sets, to a point. Where the build differs from
/// the CSS, the test says so: a segment's padding across is 8 (`space-2`), not 10, and its glyph sits 4 (`space-1`)
/// from its label, not 6; the toolbar's items are 8 apart, not 10; a sidebar row's padding is 8, not 10.
@MainActor
struct WindowGeometryTests {
    /// Each theme, without Increase Contrast and with it.
    nonisolated static let cases: [(ColorScheme, Bool)] = [
        (.light, false), (.dark, false), (.light, true), (.dark, true),
    ]

    // MARK: Segmented controls

    /// `.seg`: 34 tall with a 1 pt border; segments 28 tall, 2 in from the border and 2 apart.
    static func expectWell(_ rects: [String: CGRect], _ probe: String, segments: Int) throws {
        let control = try #require(rects[probe])
        expectRect(rects, probe, top: 0, height: 34)
        for index in 0 ..< segments {
            let name = "\(probe).segment.\(index)"
            expectRect(rects, name, top: 3, height: 28)
            if index == 0 {
                expectRect(rects, name, left: 3)
            } else {
                let before = try #require(rects["\(probe).segment.\(index - 1)"])
                expectRect(rects, name, left: before.maxX + 2)
            }
            if index == segments - 1 {
                expectRect(rects, name, right: control.maxX - 3)
            }
        }
    }

    @Test(arguments: cases)
    func `the dial is a 34 pt well of three 28 pt segments`(scheme: ColorScheme, contrast: Bool) throws {
        for depth in Depth.allCases {
            let rects = WindowCheck.rects(
                of: WindowPreviewContent.dial(depth),
                scheme: scheme,
                increasedContrast: contrast
            )
            try Self.expectWell(rects, "dial", segments: 3)
        }
    }

    /// Each segment: 8 in, the 11 pt glyph centered on the segment's height, 4 to the label, 8 after it.
    @Test(arguments: cases)
    func `each dial segment holds its glyph and label as the frame does`(scheme: ColorScheme, contrast: Bool) throws {
        let rects = WindowCheck.rects(
            of: WindowPreviewContent.dial(.detail),
            scheme: scheme,
            increasedContrast: contrast
        )
        for (index, depth) in Depth.allCases.enumerated() {
            let segment = try #require(rects["dial.segment.\(index)"])
            let glyph = "dial.glyph.\(depth.rawValue)"
            expectRect(rects, glyph, left: segment.minX + 8, top: segment.midY - 5.5, width: 11, height: 11)
            let glyphRect = try #require(rects[glyph])
            expectRect(rects, "dial.label.\(depth.rawValue)", left: glyphRect.maxX + 4, height: 18)
            let label = try #require(rects["dial.label.\(depth.rawValue)"])
            #expect(abs(label.midY - segment.midY) <= 0.5, "the \(depth.shown) label is not centered")
            #expect(abs(segment.maxX - label.maxX - 8) <= 1, "the \(depth.shown) segment's padding after its label")
        }
    }

    /// The range control: four segments of text only, 8 in and 8 after.
    @Test(arguments: cases)
    func `the range control is a well of four text segments`(scheme: ColorScheme, contrast: Bool) throws {
        let rects = WindowCheck.rects(
            of: WindowPreviewContent.range(.week),
            scheme: scheme,
            increasedContrast: contrast
        )
        try Self.expectWell(rects, "range", segments: 4)
        for (index, range) in SystemRange.allCases.enumerated() {
            let segment = try #require(rects["range.segment.\(index)"])
            expectRect(rects, "range.label.\(range.rawValue)", left: segment.minX + 8, height: 18)
            let label = try #require(rects["range.label.\(range.rawValue)"])
            #expect(abs(segment.maxX - label.maxX - 8) <= 1, "the \(range.shown) segment's padding after its label")
            #expect(abs(label.midY - segment.midY) <= 0.5, "the \(range.shown) label is not centered")
        }
    }

    // MARK: Sidebar

    /// `.nav`: 30 tall; the 16 pt symbol 8 in and centered; the name 8 after it.
    @Test(arguments: cases)
    func `a sidebar row is 30 pt with its symbol and name`(scheme: ColorScheme, contrast: Bool) {
        for selected in [true, false] {
            let rects = WindowCheck.rects(
                of: WindowPreviewContent.sidebarRow(selected: selected),
                scheme: scheme,
                increasedContrast: contrast
            )
            expectRect(rects, "row", left: 0, top: 0, width: WindowPreviewContent.sidebarRowWidth, height: 30)
            expectRect(rects, "row.symbol", left: 8, top: 7, width: 16, height: 16)
            expectRect(rects, "row.title", left: 32, top: 6, height: 18, tolerance: 1)
        }
    }

    // MARK: Content area

    /// At the first size the area under the toolbar is 972 × 708, with the toolbar's hairline along its top and the
    /// content 24 in from the sides and 20 from the top and bottom: 924 wide, so three columns of 300 (D).
    @Test(arguments: cases)
    func `the content area at the first size`(scheme: ColorScheme, contrast: Bool) {
        let rects = WindowCheck.rects(
            of: WindowPreviewContent.contentArea(),
            scheme: scheme,
            increasedContrast: contrast
        )
        expectRect(rects, "detail", left: 0, top: 0, width: 972, height: 708)
        expectRect(rects, "detail.line", left: 0, top: 0, width: 972, height: 1)
        expectRect(rects, "content", left: 24, top: 20, width: 924, height: 668)
    }

    /// At the minimum size the area is 752 × 548 and the content 704 wide: two columns of 346 (D).
    @Test(arguments: cases)
    func `the content area at the minimum size`(scheme: ColorScheme, contrast: Bool) {
        let rects = WindowCheck.rects(
            of: WindowPreviewContent.contentArea(window: WindowLayout.minimumSize),
            scheme: scheme,
            increasedContrast: contrast
        )
        expectRect(rects, "detail", left: 0, top: 0, width: 752, height: 548)
        expectRect(rects, "detail.line", left: 0, top: 0, width: 752, height: 1)
        expectRect(rects, "content", left: 24, top: 20, width: 704, height: 508)
    }

    // MARK: Toolbar items

    /// The items as B17's `.tbar` places them: the back button pulled 8 into the 20 pt padding, the title 8 after
    /// it, the controls centered on the 52 pt bar and ending 16 from its right edge, 8 apart.
    @Test(arguments: [ColorScheme.light, .dark])
    func `the toolbar's items sit where the frame puts them`(scheme: ColorScheme) throws {
        let rects = WindowCheck.rects(
            of: WindowPreviewContent.toolbar(route: .cpu, depth: .inspect, subtitle: WindowPreviewContent.demoSubtitle),
            scheme: scheme
        )
        expectRect(rects, "toolbar", left: 0, top: 0, width: 972, height: 52)
        expectRect(rects, "back", left: 12, top: 12, width: 28, height: 28)
        expectRect(rects, "title", left: 48, top: 9, height: 34)
        expectRect(rects, "title.text", left: 48, top: 9, height: 20)
        expectRect(rects, "title.subtitle", left: 48, top: 29, height: 14)
        expectRect(rects, "dial", top: 9, height: 34, right: 972 - 16)
        let dial = try #require(rects["dial"])
        expectRect(rects, "range", top: 9, height: 34, right: dial.minX - 8)
    }

    /// Without a back button or a subtitle, the title starts at the toolbar's padding and is centered on its own.
    @Test func `on the overview the title starts at the toolbar's padding`() {
        let rects = WindowCheck.rects(of: WindowPreviewContent.toolbar(route: .overview, depth: .detail, subtitle: nil))
        #expect(rects["back"] == nil, "the overview has a back button")
        expectRect(rects, "title", left: 20, top: 16, height: 20)
        #expect(rects["title.subtitle"] == nil)
    }
}
