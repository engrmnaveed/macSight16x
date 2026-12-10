// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Fills of the CPU and memory dropdowns against the color tokens, in light and dark: the surfaces, the lines between
/// regions and the chart's grid, a core's bar and its baseline, the parts of the bars on their track, and the color
/// of text. Each is sampled where nothing else is drawn, every channel within 2 of 255 (views.md §5.1).
@MainActor
struct DropdownFillTests {
    private func drawn(_ view: some View, _ scheme: ColorScheme) throws -> ([String: CGRect], Pixels) {
        let whole = view.environment(\.dropdownHeightLimit, .infinity)
        let rects = FrameCheck.rects(of: whole, scheme: scheme)
        return try (rects, #require(Pixels(ReferenceImages.render(whole, scheme: scheme))))
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `the CPU dropdown's surfaces, lines and bars are the tokens' colors`(scheme: ColorScheme) throws {
        let (rects, pixels) = try drawn(DropdownPreviewContent.cpu(), scheme)
        let header = try #require(rects["header"])
        let chart = try #require(rects["chart"])
        let plot = try #require(rects["chart.plot"])
        let bars = try #require(rects["cores.bars"])
        let split = try #require(rects["userAndSystem.bar"])

        expectFill(pixels, at: CGPoint(x: header.midX, y: header.minY + 4), rgba(.surface0, scheme), "header")
        expectFill(pixels, at: CGPoint(x: chart.maxX - 4, y: chart.minY + 4), rgba(.surface1, scheme), "chart")
        expectFill(pixels, at: CGPoint(x: 200, y: header.maxY), rgba(.line, scheme), "line under the header")
        expectFill(pixels, at: CGPoint(x: 200, y: chart.maxY), rgba(.line, scheme), "line under the chart")
        // The grid's middle line: 1 pt centered on the chart's half height.
        let grid = CGPoint(x: plot.minX + 2, y: plot.minY + DropdownLayout.chartHeight / 2 - 0.5)
        expectFill(pixels, at: grid, over(.line, .surface1, scheme), "the grid's middle line")
        // The third core (44%): its bar just above its baseline, then the baseline.
        let third = bars.minX + 2 * (DropdownLayout.coreBarMaximumWidth + DropdownLayout.coreBarGap) + 8
        expectFill(pixels, at: CGPoint(x: third, y: bars.maxY - 4), over(.ink3, .surface1, scheme), "a core's bar")
        expectFill(pixels, at: CGPoint(x: third, y: bars.maxY - 1), over(.line, .surface1, scheme), "its baseline")
        // User time in `viz-1` at the bar's start; the track in `surface-3` near its end.
        expectFill(
            pixels,
            at: CGPoint(x: split.minX + 3, y: split.minY + 2),
            over(.viz1, .surface3, scheme),
            "user time"
        )
        expectFill(
            pixels,
            at: CGPoint(x: split.maxX - 4, y: split.minY + 2),
            over(.surface3, .surface1, scheme),
            "track"
        )
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `the bar of installed memory starts with app memory in viz-1`(scheme: ColorScheme) throws {
        let (rects, pixels) = try drawn(DropdownPreviewContent.memory(), scheme)
        let bar = try #require(rects["partsBar.bar"])
        expectFill(pixels, at: CGPoint(x: bar.minX + 4, y: bar.midY), over(.viz1, .surface3, scheme), "app memory")
        expectFill(pixels, at: CGPoint(x: bar.maxX - 4, y: bar.midY), over(.surface3, .surface1, scheme), "the rest")
    }

    /// Text is sampled at its most inked pixel (see `GlanceFillTests`).
    @Test(arguments: [ColorScheme.light, .dark])
    func `text is drawn in its token's color`(scheme: ColorScheme) throws {
        let (rects, pixels) = try drawn(DropdownPreviewContent.cpu(), scheme)
        // Each part's name, the token its text is in, and the surface under it.
        let parts: [String: (text: ColorToken, under: ColorToken)] = [
            "header.title": (.ink, .surface0),
            "header.detail": (.ink2, .surface0),
            "header.value": (.ink, .surface0),
            "chart.title": (.ink2, .surface1),
        ]
        for (name, colors) in parts.sorted(by: { $0.key < $1.key }) {
            let rect = try #require(rects[name], "\(name) was not laid out")
            let inked = mostInked(pixels, in: rect, background: rgba(colors.under, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, over(colors.text, colors.under, scheme), name)
        }
    }
}
