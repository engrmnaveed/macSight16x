// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The CPU detail's fills sampled against the color tokens, in light and dark (docs/engineering/views.md §5.1): the
/// cards and their outline, the cores' wells and fills and the dashed place of a core with no reading, the chart's
/// grid and its two lines with their dash, the table's bars, the skeletons, and the color of the text in each place.
/// Each is sampled where a rendered rectangle says the part is, at 2×, within 2 of 255 on every channel.
@MainActor
struct CPUDetailFillTests {
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]
    private let now = CPUDetailSamples.now

    private func render(
        _ detail: CPUDetail = CPUDetailSamples.detail(),
        depth: Depth = .glance,
        scheme: ColorScheme,
        contrast: Bool = false
    ) throws -> (pixels: Pixels, rects: [String: CGRect]) {
        try CPUDetailCheck.render(detail, depth: depth, scheme: scheme, contrast: contrast)
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try CPUDetailCheck.part(rects, name)
    }

    // MARK: Cards

    /// The history card and the cores card are cards; the now block is not: it stands on the page.
    @Test(arguments: schemes)
    func `the cards are surface-1 on surface-0 with a line outline, and the now block is no card`(
        scheme: ColorScheme
    ) throws {
        let (pixels, rects) = try render(scheme: scheme)
        for name in ["history", "cores"] {
            let card = try part(rects, name)
            expectFill(pixels, at: CGPoint(x: card.midX, y: card.minY + 4), rgba(.surface1, scheme), "\(name)'s fill")
            let outline = over(.line, .surface1, scheme)
            expectPixel(pixels, column: Int(card.minX * 2), row: Int(card.midY * 2), outline, "\(name)'s outline")
            expectPixel(pixels, column: Int(card.minX * 2) + 1, row: Int(card.midY * 2), outline, "…its second pixel")
        }
        let now = try part(rects, "now")
        expectFill(pixels, at: CGPoint(x: now.maxX - 4, y: now.minY + 6), rgba(.surface0, scheme), "the page")
        expectFill(pixels, at: CGPoint(x: 10, y: 100), rgba(.surface0, scheme), "the content area")
    }

    @Test(arguments: schemes)
    func `with Increase Contrast the cards' outline is line-strong`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme, contrast: true)
        for name in ["history", "cores"] {
            let card = try part(rects, name)
            expectPixel(
                pixels,
                column: Int(card.minX * 2),
                row: Int(card.midY * 2),
                over(.lineStrong, .surface1, scheme),
                "\(name)'s outline"
            )
        }
    }

    // MARK: Cores

    /// A well is `surface-3` and its fill, from the bottom up to the core's share, `ink-3`.
    @Test(arguments: schemes)
    func `a core's well is surface-3 and its fill ink-3, as high as its share`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme)
        let first = try part(rects, "cores.bar.0")
        // Core 1 is at 44%: 19.4 of 44 points, from the bottom.
        expectFill(pixels, at: CGPoint(x: first.midX, y: first.minY + 3), rgba(.surface3, scheme), "the well, above")
        expectFill(pixels, at: CGPoint(x: first.midX, y: first.maxY - 25), rgba(.surface3, scheme), "…below its top")
        expectFill(pixels, at: CGPoint(x: first.midX, y: first.maxY - 14), rgba(.ink3, scheme), "the fill")
        expectFill(pixels, at: CGPoint(x: first.midX, y: first.maxY - 1), rgba(.ink3, scheme), "…to the bottom")
        // Core 12 is at 6%: 2.6 points.
        let last = try part(rects, "cores.bar.11")
        expectFill(pixels, at: CGPoint(x: last.midX, y: last.maxY - 1), rgba(.ink3, scheme), "the last core's fill")
        expectFill(pixels, at: CGPoint(x: last.midX, y: last.maxY - 6), rgba(.surface3, scheme), "…and its well")
        // A well's corners are 2 points, so the corner pixel is the card's.
        expectPixel(
            pixels,
            column: Int(first.minX * 2),
            row: Int(first.minY * 2),
            rgba(.surface1, scheme),
            "the well's corner"
        )
    }

    /// A core with no reading has a dashed outline in its well's place: an empty well would read as a core at zero.
    @Test(arguments: schemes)
    func `a core with no reading is a dashed outline, never an empty well`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(CPUDetailSamples.veryMuch, scheme: scheme)
        let silent = try part(rects, "cores.bar.6")
        expectFill(pixels, at: CGPoint(x: silent.midX, y: silent.midY), rgba(.surface1, scheme), "inside the outline")
        expectFill(pixels, at: CGPoint(x: silent.midX, y: silent.maxY - 1.5), rgba(.surface1, scheme), "no fill")
        // Along the top edge there are stretches of the outline and stretches without: a dash.
        let row = Int(silent.minY * 2)
        let outline = over(.lineStrong, .surface1, scheme)
        let surface = rgba(.surface1, scheme)
        let columns = (Int(silent.minX * 2) + 4) ..< (Int(silent.maxX * 2) - 4)
        let near = { (column: Int, color: [Int]) -> Bool in
            zip(pixels[column, row] ?? [], color).allSatisfy { abs($0 - $1) <= 2 }
        }
        #expect(columns.contains { near($0, outline) }, "the outline is drawn in line-strong")
        #expect(columns.contains { near($0, surface) }, "and has gaps")
    }

    // MARK: Chart

    /// The chart's grid is a line across its middle and one along its bottom, each 1 pt, in `line`.
    @Test(arguments: schemes)
    func `the chart's grid is a line across the middle and one along the bottom`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme)
        let chart = try part(rects, "history.chart")
        // A column three quarters across, where the sample's lines are low.
        let column = Int((chart.minX + chart.width * 0.75) * 2)
        let top = Int(chart.minY * 2)
        let line = over(.line, .surface1, scheme)
        let surface = rgba(.surface1, scheme)
        // The middle line is centered on the chart's middle: 47.5 to 48.5 pt, pixels 95 and 96.
        expectPixel(pixels, column: column, row: top + 95, line, "the middle line")
        expectPixel(pixels, column: column, row: top + 96, line, "…its second pixel")
        expectPixel(pixels, column: column, row: top + 94, surface, "above the middle line")
        expectPixel(pixels, column: column, row: top + 97, surface, "below the middle line")
        // The bottom line is the last point of the chart: 95 to 96 pt, pixels 190 and 191.
        expectPixel(pixels, column: column, row: top + 190, line, "the bottom line")
        expectPixel(pixels, column: column, row: top + 191, line, "…its second pixel")
        // The top has no line: 100% is the edge of the scale, not a grid line.
        expectPixel(pixels, column: column, row: top + 1, surface, "no line at the top")
    }

    /// A detail whose user time is flat at 75% and whose system time is flat at 25%, over the hour.
    private func flat() -> CPUDetail {
        let window = ChartRange.lastHour.window(endingAt: now)
        func line(_ share: Double) -> SystemMetricLine {
            SystemMetricLine(VitalMetric(
                unit: .fraction,
                availability: .available,
                series: VitalSeries(readInterval: nil, points: [
                    VitalPoint(time: window.start, reading: .known(share)),
                    VitalPoint(time: now.addingTimeInterval(-1), reading: .known(share)),
                ])
            ))
        }
        let calm = CPUDetailSamples.detail()
        return CPUDetail(
            now: now, range: .lastHour, usage: line(1), user: line(0.75), system: line(0.25), cores: calm.cores,
            loadAverages: calm.loadAverages, coreCount: calm.coreCount, bootTime: calm.bootTime, topUsers: nil
        )
    }

    /// User time is `viz-1` and solid, system time `viz-2` and dashed: they differ by more than color.
    @Test(arguments: schemes)
    func `user time is viz-1 and solid, system time viz-2 and dashed`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(flat(), scheme: scheme)
        let chart = try part(rects, "history.chart")
        let top = Int(chart.minY * 2)
        // 75% is 24 pt down the chart's 96: the stroke covers pixel rows 47 and 48 whole (1.25 pt wide).
        let user = mix(.viz1, .surface1, coverage: 1, scheme)
        let system = mix(.viz2, .surface1, coverage: 1, scheme)
        let surface = rgba(.surface1, scheme)
        for offset in stride(from: 6, to: 800, by: 37) {
            expectPixel(pixels, column: Int(chart.minX * 2) + offset, row: top + 48, user, "the user line is solid")
        }
        // 25% is 72 pt down. A dash is 3 on and 2 off from the start of the line: inside the second, 6.5 pt along,
        // the stroke is whole. From 5 pt to 55 pt there are ten gaps, where a pixel is nearer the surface than the
        // stroke; the user line has none.
        let start = Int(chart.minX * 2)
        expectPixel(pixels, column: start + 13, row: top + 144, system, "inside a dash")
        let isLight = { (pixel: [Int]) -> Bool in
            let distance = { (other: [Int]) in zip(pixel.prefix(3), other).map { ($0 - $1) * ($0 - $1) }.reduce(0, +) }
            return distance(surface) < distance(system)
        }
        let gaps = { (row: Int) -> Int in
            var count = 0
            var wasLight = false
            for column in (start + 10) ..< (start + 110) {
                let light = isLight(pixels[column, row] ?? [])
                if light, !wasLight {
                    count += 1
                }
                wasLight = light
            }
            return count
        }
        #expect(gaps(top + 144) == 10, "the system line has a gap every 5 pt")
        #expect(gaps(top + 48) == 0, "the user line is solid")
    }

    /// Nothing is drawn where nothing was read: with five minutes of readings, the chart is bare to their left, bar
    /// its two grid lines.
    @Test(arguments: schemes)
    func `nothing is drawn where nothing was read`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(CPUDetailSamples.collecting, scheme: scheme)
        let chart = try part(rects, "history.chart")
        let top = Int(chart.minY * 2)
        let surface = rgba(.surface1, scheme)
        let line = over(.line, .surface1, scheme)
        let gridRows: Set<Int> = [top + 95, top + 96, top + 190, top + 191]
        let left = Int(chart.minX * 2) ..< Int((chart.minX + chart.width * 0.7) * 2)
        var stray = 0
        for row in top ..< top + 192 {
            for column in left {
                let expected = gridRows.contains(row) ? line : surface
                if !zip(pixels[column, row] ?? [], expected).allSatisfy({ abs($0 - $1) <= 2 }) {
                    stray += 1
                }
            }
        }
        #expect(stray == 0, "\(stray) pixels of the chart's left 70% are not the grid or the card")
    }
}
