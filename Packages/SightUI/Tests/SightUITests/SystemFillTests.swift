// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The System overview's fills sampled against the color tokens, in light and dark (docs/engineering/views.md §5.1):
/// the cards and their outline, the table's bands, a notice, a skeleton, each line of a chart with its stroke width and
/// its dash, a legend key's line, and the color of the text in each place. Each is sampled where a rendered rectangle
/// says the part is, at 2×, within 2 of 255 on every channel.
@MainActor
struct SystemFillTests {
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]
    private let now = SystemSamples.now

    /// A render of the overview at a depth, with what it drew where.
    private func render(
        _ overview: SystemOverview = SystemSamples.overview(),
        depth: Depth = .glance,
        scheme: ColorScheme,
        contrast: Bool = false
    ) throws -> (pixels: Pixels, rects: [String: CGRect]) {
        // From 16× the overview is drawn whole, with its first app open.
        let view = depth == .inspect
            ? AnyView(SystemPreviewContent.overview(depth: depth))
            : AnyView(SystemPreviewContent.content(overview, depth: depth))
        return try (
            WindowCheck.pixels(of: view, scheme: scheme, increasedContrast: contrast),
            WindowCheck.rects(of: view, scheme: scheme, increasedContrast: contrast)
        )
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    // MARK: Cards

    @Test(arguments: schemes)
    func `a card is surface-1 on surface-0 with a line outline`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme)
        let card = try part(rects, "panel.cpu")
        // Between the card's top edge and its header, where nothing is drawn.
        expectFill(pixels, at: CGPoint(x: card.midX, y: card.minY + 4), rgba(.surface1, scheme), "the card's fill")
        expectFill(pixels, at: CGPoint(x: 10, y: 100), rgba(.surface0, scheme), "the content area")
        // The outline is 1 pt inside the card's left edge, over the fill.
        let outline = over(.line, .surface1, scheme)
        expectPixel(pixels, column: Int(card.minX * 2), row: Int(card.midY * 2), outline, "the card's left outline")
        expectPixel(pixels, column: Int(card.minX * 2) + 1, row: Int(card.midY * 2), outline, "…its second pixel")
        expectPixel(
            pixels,
            column: Int(card.minX * 2) + 2,
            row: Int(card.midY * 2) - 40,
            rgba(.surface1, scheme),
            "inside it"
        )
    }

    /// With Increase Contrast cards gain a `line-strong` outline (tokens.json, `increaseContrast.rules`).
    @Test(arguments: schemes)
    func `with Increase Contrast the card's outline is line-strong`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme, contrast: true)
        let card = try part(rects, "panel.cpu")
        let outline = over(.lineStrong, .surface1, scheme)
        expectPixel(pixels, column: Int(card.minX * 2), row: Int(card.midY * 2), outline, "the card's left outline")
    }

    @Test(arguments: schemes)
    func `the table is a card too, with surface-2 bands for its header and an open app's processes`(
        scheme: ColorScheme
    ) throws {
        let (pixels, rects) = try render(depth: .inspect, scheme: scheme)
        let table = try part(rects, "table")
        expectFill(pixels, at: CGPoint(x: table.midX, y: table.minY + 3), rgba(.surface1, scheme), "the table's fill")
        let header = try part(rects, "table.header")
        // Between an app's name and its figures, where a row has no text.
        let clear = table.minX + 200
        expectFill(pixels, at: CGPoint(x: clear, y: header.midY), rgba(.surface2, scheme), "the header's band")
        let process = try part(rects, "table.process.47102")
        expectFill(pixels, at: CGPoint(x: clear, y: process.midY), rgba(.surface2, scheme), "an open app's process")
        let app = try part(rects, "table.row.0")
        expectFill(pixels, at: CGPoint(x: clear, y: app.midY), rgba(.surface1, scheme), "an app's own row")
        // The band is square-edged: the frame's rows are, and the card's corners belong to the card alone.
        expectPixel(
            pixels,
            column: Int(process.minX * 2) + 2,
            row: Int(process.minY * 2) + 2,
            rgba(.surface2, scheme),
            "its corner"
        )
    }

    @Test(arguments: schemes)
    func `a notice is surface-2`(scheme: ColorScheme) throws {
        let view = SystemPreviewContent.content(SystemSamples.offline, depth: .glance)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let notice = try part(rects, "notice")
        expectFill(pixels, at: CGPoint(x: notice.minX + 3, y: notice.midY), rgba(.surface2, scheme), "the notice")
    }

    @Test(arguments: schemes)
    func `a skeleton is surface-3`(scheme: ColorScheme) throws {
        let view = SystemPreviewContent.content(SystemSamples.loading, depth: .glance)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let chart = try part(rects, "panel.cpu.chart")
        expectFill(pixels, at: CGPoint(x: chart.midX, y: chart.midY), rgba(.surface3, scheme), "the chart's block")
        let users = try part(rects, "panel.cpu.users")
        expectFill(
            pixels,
            at: CGPoint(x: users.minX + 20, y: users.minY + 14),
            rgba(.surface3, scheme),
            "a row's block"
        )
    }

    // MARK: Text

    /// The pixel farthest from the background in a rectangle is the text's own color: at 2× each glyph has a stem that
    /// covers whole pixels.
    private func expectInk(
        _ pixels: Pixels,
        _ rects: [String: CGRect],
        _ name: String,
        _ token: ColorToken,
        _ scheme: ColorScheme,
        background: ColorToken = .surface1
    ) throws {
        let rect = try part(rects, name)
        let ink = mostInked(pixels, in: rect, background: rgba(background, scheme))
        expectPixel(pixels, column: ink.column, row: ink.row, rgba(token, scheme), "\(name) is \(token.name)")
    }

    @Test(arguments: schemes)
    func `a panel's label and second line are ink-3, its value ink`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme)
        try expectInk(pixels, rects, "panel.cpu.header.label", .ink3, scheme)
        try expectInk(pixels, rects, "panel.cpu.header.value", .ink, scheme)
        try expectInk(pixels, rects, "panel.cpu.header.detail", .ink3, scheme)
        try expectInk(pixels, rects, "panel.memory.header.detail", .ink3, scheme)
    }

    @Test(arguments: schemes)
    func `a row's name and figure are ink and the battery's caption is ink-3`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme)
        try expectInk(pixels, rects, "panel.cpu.row.0.name", .ink, scheme)
        try expectInk(pixels, rects, "panel.cpu.row.0.figure", .ink, scheme)
        try expectInk(pixels, rects, "panel.battery.row.0.caption", .ink3, scheme)
    }

    @Test(arguments: schemes)
    func `the table's title is ink-3 and its figures are ink`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(depth: .detail, scheme: scheme)
        try expectInk(pixels, rects, "table.more", .ink3, scheme)
    }

    // MARK: Lines

    /// A flat line across the hour at a share of the chart's height.
    private func flat(_ share: Double) -> VitalMetric {
        let window = ChartRange.lastHour.window(endingAt: now)
        return VitalMetric(
            unit: .fraction,
            availability: .available,
            series: VitalSeries(readInterval: nil, points: [
                VitalPoint(time: window.start, reading: .known(share)),
                VitalPoint(time: now.addingTimeInterval(-1), reading: .known(share)),
            ])
        )
    }

    private func chart(_ lines: [(SystemChartStyle, Double)], contrast: Bool = false) -> some View {
        let window = ChartRange.lastHour.window(endingAt: now)
        return SystemChart(
            lines: lines.map { SystemChartLine(metric: flat($0.1), style: $0.0) },
            window: window,
            scale: .fraction,
            keys: [],
            spoken: SpokenElement(label: "chart"),
            audio: SystemChartDescriptor(
                title: "chart", rangeName: "", lines: [], window: window, scale: .fraction, now: now,
                formatter: FixedRendering.formatter
            )
        )
        .frame(width: 276)
        .background(SightColor.surface1)
        .environment(\.sightIncreasedContrast, contrast)
    }

    /// A line whose centre falls a quarter pixel into a row at 2×: 55.25 of 112 pixels down.
    private static let quarter = 1 - 55.25 / 112

    @Test(arguments: schemes, [false, true])
    func `a line is stroked in ink-3, at its width for the contrast setting`(
        scheme: ColorScheme,
        contrast: Bool
    ) throws {
        let pixels = try WindowCheck.pixels(of: chart([(.neutral, Self.quarter)], contrast: contrast), scheme: scheme)
        let column = pixels.width / 2
        let ink = mix(.ink3, .surface1, coverage: 1, scheme)
        let half = mix(.ink3, .surface1, coverage: 0.5, scheme)
        let surface = rgba(.surface1, scheme)
        let width = contrast ? "1.75" : "1.25"
        expectPixel(pixels, column: column, row: 54, ink, "above the middle of a \(width) pt stroke")
        expectPixel(pixels, column: column, row: 55, ink, "the middle of a \(width) pt stroke")
        expectPixel(pixels, column: column, row: 56, contrast ? ink : half, "below the middle, \(width) pt")
        expectPixel(pixels, column: column, row: 53, contrast ? half : surface, "above it, \(width) pt")
        expectPixel(pixels, column: column, row: 40, surface, "well above the stroke")
    }

    /// The grid is one 1 pt line along the bottom of the chart, in `line`, and nothing is drawn where there is no data.
    @Test(arguments: schemes)
    func `the chart's grid is one line along its bottom`(scheme: ColorScheme) throws {
        let empty = chart([])
        let pixels = try WindowCheck.pixels(of: empty, scheme: scheme)
        let line = over(.line, .surface1, scheme)
        expectPixel(pixels, column: 100, row: 110, line, "the grid's line")
        expectPixel(pixels, column: 100, row: 111, line, "…its second pixel")
        expectPixel(pixels, column: 100, row: 109, rgba(.surface1, scheme), "above the grid")
        expectPixel(pixels, column: 100, row: 56, rgba(.surface1, scheme), "no middle line")
    }

    @Test(arguments: schemes)
    func `the first line is viz-1 and solid, the second viz-2 and dashed`(scheme: ColorScheme) throws {
        // The first at 0.75 and the second at 0.5 of the height: rows 28 and 56 of 112 pixels.
        let pixels = try WindowCheck.pixels(of: chart([(.first, 0.75), (.second, 0.5)]), scheme: scheme)
        let (first, second) = (mix(.viz1, .surface1, coverage: 1, scheme), mix(.viz2, .surface1, coverage: 1, scheme))
        let surface = rgba(.surface1, scheme)
        let isLight = { (pixel: [Int]) -> Bool in
            let distance = { (other: [Int]) in zip(pixel.prefix(3), other).map { ($0 - $1) * ($0 - $1) }.reduce(0, +) }
            return distance(surface) < distance(second)
        }
        // From 5 pt to 55 pt along the line: ten dash periods.
        let columns = 5 * 2 ..< 55 * 2
        let gaps = { (row: Int) -> Int in
            var count = 0
            var wasLight = false
            for column in columns {
                let light = isLight(pixels[column, row] ?? [])
                if light, !wasLight {
                    count += 1
                }
                wasLight = light
            }
            return count
        }
        expectPixel(pixels, column: 200, row: 28, first, "the first line")
        #expect(gaps(28) == 0, "the first line is solid")
        #expect(gaps(56) == 10, "the second line has a gap every 5 pt")
        // Inside a dash, 1.5 pt from its start, the stroke covers whole pixels.
        expectPixel(pixels, column: 6 * 2 + 3, row: 56, second, "inside a dash")
    }

    // MARK: Keys

    @Test(arguments: schemes)
    func `a key's line sample is its line's color and dash`(scheme: ColorScheme) throws {
        let view = SystemPreviewContent.content(SystemSamples.overview(), depth: .glance)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let received = try part(rects, "panel.network.key.0")
        let sent = try part(rects, "panel.network.key.1")
        expectFill(
            pixels,
            at: CGPoint(x: received.minX + 6, y: received.midY),
            mix(.viz1, .surface1, coverage: 1, scheme),
            "received"
        )
        expectFill(
            pixels,
            at: CGPoint(x: sent.minX + 1.5, y: sent.midY),
            mix(.viz2, .surface1, coverage: 1, scheme),
            "sent, in a dash"
        )
        expectFill(
            pixels,
            at: CGPoint(x: sent.minX + 4, y: sent.midY),
            rgba(.surface1, scheme),
            "sent, between two dashes"
        )
        // The label, after the 14 pt line and its 4 pt gap, is ink-2.
        let label = CGRect(x: received.minX + 18, y: received.minY, width: received.width - 18, height: received.height)
        let ink = mostInked(pixels, in: label, background: rgba(.surface1, scheme))
        expectPixel(pixels, column: ink.column, row: ink.row, rgba(.ink2, scheme), "the key's label is ink-2")
    }

    // MARK: The bar

    @Test(arguments: schemes)
    func `the disk's bar is ink-3 for the used part on surface-3`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme)
        let bar = try part(rects, "panel.disk.bar")
        // 582 of 994 used: the first 58.5% of the bar.
        expectFill(
            pixels,
            at: CGPoint(x: bar.minX + bar.width * 0.3, y: bar.midY),
            rgba(.ink3, scheme),
            "the used part"
        )
        expectFill(
            pixels,
            at: CGPoint(x: bar.minX + bar.width * 0.85, y: bar.midY),
            rgba(.surface3, scheme),
            "the free part"
        )
    }
}
