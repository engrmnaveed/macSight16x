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

    /// The pixels of a bar in a band of columns beside an edge, every row but the first and last (`from` and `to` in
    /// points, at 2×).
    private func band(_ pixels: Pixels, _ bar: CGRect, from: CGFloat, to: CGFloat) -> [[Int]] {
        let rows = Int(bar.minY * 2) + 1 ..< Int(bar.maxY * 2) - 1
        let columns = Int((from * 2).rounded(.up)) ..< Int((to * 2).rounded(.down))
        return rows.flatMap { row in columns.compactMap { pixels[$0, row] } }
    }

    private func near(_ pixel: [Int], _ color: [Int]) -> Bool {
        zip(pixel.prefix(3), color.prefix(3)).allSatisfy { abs($0 - $1) <= 2 }
    }

    /// A striped part is cut to its own share: just before it, the part on its left is solid `viz-1`; just after it,
    /// no pixel carries its `viz-2` (A7a: system ends at its 6%; A7b: wired neither covers the end of app nor runs into
    /// compressed).
    @Test(arguments: [ColorScheme.light, .dark])
    func `a striped part never spills past its share`(scheme: ColorScheme) throws {
        let cpu = try drawn(DropdownPreviewContent.cpu(), scheme)
        let split = try #require(cpu.0["userAndSystem.bar"])
        let shares = [DropdownSamples.cpu.user, DropdownSamples.cpu.system].compactMap {
            $0.currentValue(at: DropdownSamples.now)
        }
        let cpuWidths = ShareBar.widths(shares.map { ShareBar.Part(share: $0, fill: .neutral) }, total: split.width)
        let userEnd = split.minX + cpuWidths[0]
        let systemEnd = userEnd + cpuWidths[1]
        let beforeSystem = band(cpu.1, split, from: userEnd - 3, to: userEnd - 0.5)
        #expect(!beforeSystem.isEmpty && beforeSystem.allSatisfy { near($0, over(.viz1, .surface3, scheme)) })
        let afterSystem = band(cpu.1, split, from: systemEnd + 0.5, to: systemEnd + 9)
        #expect(!afterSystem.isEmpty && afterSystem.allSatisfy { near($0, over(.surface3, .surface1, scheme)) })

        let memory = try drawn(DropdownPreviewContent.memory(), scheme)
        let bar = try #require(memory.0["partsBar.bar"])
        let memoryShares = try #require(DropdownSamples.memory.barShares())
        let memoryWidths = ShareBar.widths(
            memoryShares.map { ShareBar.Part(share: $0, fill: .neutral) },
            total: bar.width
        )
        let appEnd = bar.minX + memoryWidths[0]
        let wiredEnd = appEnd + memoryWidths[1]
        let beforeWired = band(memory.1, bar, from: appEnd - 12, to: appEnd - 0.5)
        #expect(!beforeWired.isEmpty && beforeWired.allSatisfy { near($0, over(.viz1, .surface3, scheme)) })
        let afterWired = band(memory.1, bar, from: wiredEnd + 0.5, to: wiredEnd + 13)
        #expect(!afterWired.isEmpty && !afterWired.contains { near($0, over(.viz2, .surface3, scheme)) })
    }

    /// The dots between the load averages are in the numbers' ink, as the frame sets them in one run of text (A7a).
    @Test(arguments: [ColorScheme.light, .dark])
    func `the dots between the load averages are in ink`(scheme: ColorScheme) throws {
        let (rects, pixels) = try drawn(DropdownPreviewContent.cpu(), scheme)
        // " · " is a space, the dot and a space: the middle third holds the dot and none of the digits beside it.
        let separator = try #require(rects["loadAndUptime.separator"])
        let dot = separator.insetBy(dx: separator.width / 3, dy: 0)
        let inked = mostInked(pixels, in: dot, background: rgba(.surface1, scheme))
        expectPixel(pixels, column: inked.column, row: inked.row, over(.ink, .surface1, scheme), "the dot")
    }

    /// Before the system first reports a pressure, a quiet fixed text in `ink-2`, never a skeleton.
    @Test(arguments: [ColorScheme.light, .dark])
    func `pressure not reported yet is quiet text in ink-2`(scheme: ColorScheme) throws {
        let (rects, pixels) = try drawn(DropdownPreviewContent.memoryStates(), scheme)
        let value = try #require(rects["pressure.value"])
        #expect(value.width > 60, "the words, not a placeholder block")
        let inked = mostInked(pixels, in: value, background: rgba(.surface1, scheme))
        expectPixel(pixels, column: inked.column, row: inked.row, over(.ink2, .surface1, scheme), "not reported yet")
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
