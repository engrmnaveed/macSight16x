// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The main window's parts sampled against the color tokens at 2×, in light and dark (docs/engineering/views.md
/// §5.1, §7): the segmented well and its border, a selected segment's fill and inset line, the glyphs and labels, a
/// sidebar row selected and not, its Increase Contrast outline, and the content area with its hairline.
///
/// Each pixel must be its token's color within 2 of 255. Increase Contrast's colors come from the asset catalog,
/// which a render here does not get (views.md §3); what Sight draws differently for it, the selected row's outline,
/// goes through `sightIncreasedContrast`.
@MainActor
struct WindowFillTests {
    // MARK: Segmented controls

    /// The well, its border and the selected segment, on the dial at each depth.
    @Test(arguments: [ColorScheme.light, .dark])
    func `the dial's well, border and selected segment are their tokens`(scheme: ColorScheme) throws {
        for (index, depth) in Depth.allCases.enumerated() {
            let render = try SegmentedRender(WindowPreviewContent.dial(depth), probe: "dial", scheme: scheme)
            try Self.expectWell(render, selected: index, segments: 3)
        }
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `the range control's well, border and selected segment are their tokens`(scheme: ColorScheme) throws {
        for (index, range) in SystemRange.allCases.enumerated() {
            let render = try SegmentedRender(WindowPreviewContent.range(range), probe: "range", scheme: scheme)
            try Self.expectWell(render, selected: index, segments: 4)
        }
    }

    /// The selected glyph in `accent`, the others in `ink-3`; the selected label in `ink`, the others in `ink-2`.
    @Test(arguments: [ColorScheme.light, .dark])
    func `the dial's glyphs and labels are their tokens`(scheme: ColorScheme) throws {
        let view = WindowPreviewContent.dial(.detail)
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        for depth in Depth.allCases {
            let isSelected = depth == .detail
            let glyph = try #require(rects["dial.glyph.\(depth.rawValue)"])
            // The first cell's middle: a whole cell in every glyph (11, 5 or 2 pt, from the glyph's corner).
            expectFill(
                pixels,
                at: CGPoint(x: glyph.minX + 1, y: glyph.minY + 1),
                rgba(isSelected ? .accent : .ink3, scheme),
                "the \(depth.shown) glyph"
            )
            let background = isSelected ? rgba(.accentSoft, scheme) : rgba(.surface2, scheme)
            let label = try #require(rects["dial.label.\(depth.rawValue)"])
            let inked = mostInked(pixels, in: label, background: background)
            expectPixel(
                pixels,
                column: inked.column,
                row: inked.row,
                rgba(isSelected ? .ink : .ink2, scheme),
                "the \(depth.shown) label"
            )
        }
    }

    /// The 4× glyph is four cells with a 1 pt gap between them, and the 16× glyph sixteen: the gaps show the well.
    @Test(arguments: [ColorScheme.light, .dark])
    func `the glyphs have their cells and gaps`(scheme: ColorScheme) throws {
        let view = WindowPreviewContent.dial(.glance)
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        let well = rgba(.surface2, scheme)
        let ink = rgba(.ink3, scheme)
        let four = try #require(rects["dial.glyph.4"])
        expectFill(pixels, at: CGPoint(x: four.minX + 5, y: four.minY + 1), well, "the gap between the 4× cells")
        expectFill(pixels, at: CGPoint(x: four.minX + 6, y: four.minY + 1), ink, "the 4× glyph's second cell")
        let sixteen = try #require(rects["dial.glyph.16"])
        for column in 0 ..< 4 {
            let left = sixteen.minX + CGFloat(column) * 3
            expectFill(pixels, at: CGPoint(x: left, y: sixteen.minY + 9), ink, "16× cell \(column) of the last row")
            if column < 3 {
                expectFill(pixels, at: CGPoint(x: left + 2, y: sixteen.minY + 9), well, "16× gap after \(column)")
            }
        }
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `the range control's labels are their tokens`(scheme: ColorScheme) throws {
        let view = WindowPreviewContent.range(.day)
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        for range in SystemRange.allCases {
            let isSelected = range == .day
            let label = try #require(rects["range.label.\(range.rawValue)"])
            let background = isSelected ? rgba(.accentSoft, scheme) : rgba(.surface2, scheme)
            let inked = mostInked(pixels, in: label, background: background)
            expectPixel(
                pixels,
                column: inked.column,
                row: inked.row,
                rgba(isSelected ? .ink : .ink2, scheme),
                "the \(range.shown) label"
            )
        }
    }

    // MARK: Sidebar

    /// Selected: `accent-soft` behind the row, the symbol in `accent`, the name in `ink`. Not selected: nothing behind
    /// it (the sidebar's glass shows), the symbol and name in `ink`.
    @Test(arguments: [ColorScheme.light, .dark])
    func `a sidebar row's fill, symbol and name are their tokens`(scheme: ColorScheme) throws {
        for selected in [true, false] {
            let view = WindowPreviewContent.sidebarRow(selected: selected)
            let rects = WindowCheck.rects(of: view, scheme: scheme)
            let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
            let fill = selected ? rgba(.accentSoft, scheme) : [0, 0, 0, 0]
            expectFill(pixels, at: CGPoint(x: 4, y: 15), fill, selected ? "the selected row" : "an unselected row")
            expectFill(pixels, at: CGPoint(x: 150, y: 2), fill, selected ? "the selected row" : "an unselected row")
            // Edges: the fill reaches the row's own edge, with no line on it.
            expectPixel(pixels, column: 0, row: 30, fill, "the row's left edge")
            let symbol = try #require(rects["row.symbol"])
            let inkedSymbol = mostInked(pixels, in: symbol, background: fill)
            expectPixel(
                pixels,
                column: inkedSymbol.column,
                row: inkedSymbol.row,
                rgba(selected ? .accent : .ink, scheme),
                "the symbol"
            )
            let title = try #require(rects["row.title"])
            let inkedTitle = mostInked(pixels, in: title, background: fill)
            expectPixel(pixels, column: inkedTitle.column, row: inkedTitle.row, rgba(.ink, scheme), "the name")
        }
    }

    /// Increase Contrast gives the selected row a 1 pt inset `accent` line, and an unselected row none.
    @Test(arguments: [ColorScheme.light, .dark])
    func `with Increase Contrast the selected row has an inset accent line`(scheme: ColorScheme) throws {
        let selected = try WindowCheck.pixels(
            of: WindowPreviewContent.sidebarRow(selected: true),
            scheme: scheme,
            increasedContrast: true
        )
        let line = rgba(.accent, scheme)
        expectPixel(selected, column: 0, row: 30, line, "the line's outer pixel on the left")
        expectPixel(selected, column: 1, row: 30, line, "the line's inner pixel on the left")
        expectPixel(selected, column: 2, row: 30, rgba(.accentSoft, scheme), "the fill inside the line")
        expectPixel(selected, column: 200, row: 0, line, "the line along the top")
        expectPixel(selected, column: 200, row: 59, line, "the line along the bottom")
        let unselected = try WindowCheck.pixels(
            of: WindowPreviewContent.sidebarRow(.agents, selected: false),
            scheme: scheme,
            increasedContrast: true
        )
        expectPixel(unselected, column: 0, row: 30, [0, 0, 0, 0], "an unselected row's edge")
    }

    /// Every section's symbol draws: a name the system does not know would leave its box empty.
    @Test func `every section's symbol draws`() throws {
        for section in MainSection.allCases {
            let view = WindowPreviewContent.sidebarRow(section, selected: false)
            let rects = WindowCheck.rects(of: view)
            let pixels = try WindowCheck.pixels(of: view, scheme: .light)
            let symbol = try #require(rects["row.symbol"])
            let inked = mostInked(pixels, in: symbol, background: [0, 0, 0, 0])
            #expect(
                (pixels[inked.column, inked.row]?[3] ?? 0) > 200,
                "\(section)'s symbol \(section.symbol) drew nothing"
            )
        }
    }

    // MARK: Toolbar items

    /// The title in `ink`, the subtitle under it in `ink-2`, the back button's chevron in `ink` on no fill, on the
    /// toolbar's `surface-0`.
    @Test(arguments: [ColorScheme.light, .dark])
    func `the title, its subtitle and the back button are their tokens`(scheme: ColorScheme) throws {
        let view = WindowPreviewContent.toolbar(
            route: .cpu,
            depth: .inspect,
            subtitle: WindowPreviewContent.demoSubtitle
        )
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        let surface = rgba(.surface0, scheme)
        let parts: [(String, ColorToken)] = [("title.text", .ink), ("title.subtitle", .ink2), ("back", .ink)]
        for (part, token) in parts {
            let rect = try #require(rects[part])
            let inked = mostInked(pixels, in: rect, background: surface)
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(token, scheme), part)
        }
        let back = try #require(rects["back"])
        expectFill(pixels, at: CGPoint(x: back.minX + 2, y: back.minY + 2), surface, "the back button's quiet fill")
        expectFill(pixels, at: CGPoint(x: 600, y: 26), surface, "the toolbar's surface")
    }

    // MARK: Content area

    /// Solid `surface-0`, with the toolbar's 1 pt hairline in `line` along the top, at the first size and the minimum.
    @Test(arguments: [ColorScheme.light, .dark], [WindowLayout.firstSize, WindowLayout.minimumSize])
    func `the content area is surface-0 under a hairline`(scheme: ColorScheme, window: CGSize) throws {
        let pixels = try WindowCheck.pixels(of: WindowPreviewContent.contentArea(window: window), scheme: scheme)
        let size = WindowLayout.detailSize(window: window)
        let line = rgba(.line, scheme)
        let surface = rgba(.surface0, scheme)
        for column in [0, Int(size.width), Int(size.width * 2) - 1] {
            expectPixel(pixels, column: column, row: 0, line, "the hairline's top pixel")
            expectPixel(pixels, column: column, row: 1, line, "the hairline's bottom pixel")
            expectPixel(pixels, column: column, row: 2, surface, "the area under the hairline")
        }
        expectFill(pixels, at: CGPoint(x: size.width / 2, y: size.height / 2), surface, "the middle of the area")
        expectFill(pixels, at: CGPoint(x: 1, y: size.height - 1), surface, "the bottom left corner")
        #expect(pixels.width == Int(size.width * 2) && pixels.height == Int(size.height * 2))
    }

    // MARK: Helpers

    /// Checks a segmented control's well and border, then each segment: the selected one's fill and inset line, the
    /// others showing the well.
    static func expectWell(
        _ render: SegmentedRender,
        selected: Int,
        segments: Int
    ) throws {
        try render.expectWell()
        for index in 0 ..< segments {
            try render.expectSegment(index, isSelected: index == selected)
        }
    }
}

/// A render of a segmented control, and what its pixels are checked against.
@MainActor
struct SegmentedRender {
    let pixels: Pixels
    let rects: [String: CGRect]
    let probe: String
    let scheme: ColorScheme

    /// Renders a control, measured and drawn at 2×.
    init(_ view: some View, probe: String, scheme: ColorScheme) throws {
        rects = WindowCheck.rects(of: view, scheme: scheme)
        pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        self.probe = probe
        self.scheme = scheme
    }

    private var well: [Int] {
        rgba(.surface2, scheme)
    }

    /// The border in `line-strong` all round, and the well in `surface-2` inside it.
    func expectWell() throws {
        let control = try #require(rects[probe])
        let middle = Int(control.midY * 2)
        let border = rgba(.lineStrong, scheme)
        expectPixel(pixels, column: 0, row: middle, border, "\(probe)'s border")
        expectPixel(pixels, column: 1, row: middle, border, "\(probe)'s border")
        expectPixel(pixels, column: 2, row: middle, well, "\(probe)'s well")
        expectPixel(pixels, column: 5, row: middle, well, "\(probe)'s well")
        expectPixel(pixels, column: Int(control.maxX * 2) - 1, row: middle, border, "\(probe)'s right border")
        expectPixel(pixels, column: 200, row: 0, border, "\(probe)'s top border")
    }

    /// A selected segment: `accent-soft` with a 1 pt inset `accent` line. Another: the well shows through, with no
    /// line. Between two segments, the well.
    func expectSegment(_ index: Int, isSelected: Bool) throws {
        let segment = try #require(rects["\(probe).segment.\(index)"])
        let middle = Int(segment.midY * 2)
        let inside = CGPoint(x: segment.minX + 4, y: segment.midY)
        let edge = Int(segment.minX * 2)
        let what = "\(probe) segment \(index)"
        if isSelected {
            expectFill(pixels, at: inside, rgba(.accentSoft, scheme), what)
            expectPixel(pixels, column: edge, row: middle, rgba(.accent, scheme), "\(what)'s line")
            expectPixel(pixels, column: edge + 1, row: middle, rgba(.accent, scheme), "\(what)'s line")
            expectPixel(pixels, column: edge + 2, row: middle, rgba(.accentSoft, scheme), what)
        } else {
            expectFill(pixels, at: inside, well, "\(what) shows the well")
            expectPixel(pixels, column: edge, row: middle, well, "\(what) has no line")
        }
        if index > 0 {
            expectFill(pixels, at: CGPoint(x: segment.minX - 1, y: segment.midY), well, "the gap before \(what)")
        }
    }
}
