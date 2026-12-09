// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Fills of Glance against the color tokens, in light and dark: surfaces, dividers, meter cells, a sparkline's stroke,
/// its width and its dash, the quiet button's Increase Contrast outline, and the color of text. Each is sampled where
/// nothing else is drawn, every channel within 2 of 255. These run in CI on every macOS release, where the pixel layer
/// may be skipped (views.md §5.1).
@MainActor
struct GlanceFillTests {
    /// A token's value in a theme, as RGBA.
    private func rgba(_ token: ColorToken, _ scheme: ColorScheme) -> [Int] {
        let color = scheme == .dark ? token.dark : token.light
        return [Int((color.rgb >> 16) & 0xFF), Int((color.rgb >> 8) & 0xFF), Int(color.rgb & 0xFF), Int(color.alpha)]
    }

    /// A translucent token over an opaque one, as an opaque color.
    private func over(_ top: ColorToken, _ bottom: ColorToken, _ scheme: ColorScheme) -> [Int] {
        let (front, back) = (rgba(top, scheme), rgba(bottom, scheme))
        let alpha = Double(front[3]) / 255
        return (0 ..< 3).map { Int((Double(front[$0]) * alpha + Double(back[$0]) * (1 - alpha)).rounded()) } + [255]
    }

    /// A token drawn over another with a coverage from 0 to 1, as antialiasing blends an edge pixel.
    private func mix(_ top: ColorToken, _ bottom: ColorToken, coverage: Double, _ scheme: ColorScheme) -> [Int] {
        let (front, back) = (over(top, bottom, scheme), rgba(bottom, scheme))
        return (0 ..< 3).map { Int((Double(front[$0]) * coverage + Double(back[$0]) * (1 - coverage)).rounded()) }
            + [255]
    }

    private func expectPixel(
        _ pixels: Pixels,
        column: Int,
        row: Int,
        _ expected: [Int],
        _ what: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let actual = pixels[column, row] ?? []
        let close = actual.count == 4 && zip(actual, expected).allSatisfy { abs($0 - $1) <= 2 }
        #expect(
            close,
            "\(what) at pixel (\(column), \(row)) is \(actual), expected \(expected)",
            sourceLocation: sourceLocation
        )
    }

    private func expectFill(
        _ pixels: Pixels,
        at point: CGPoint,
        _ expected: [Int],
        _ what: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        // Points to pixels at 2×; the point is chosen at a pixel's corner, so this is the pixel below and right.
        let actual = pixels[Int(point.x * 2), Int(point.y * 2)] ?? []
        let close = actual.count == 4 && zip(actual, expected).allSatisfy { abs($0 - $1) <= 2 }
        #expect(close, "\(what) at \(point) is \(actual), the token is \(expected)", sourceLocation: sourceLocation)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `surfaces, dividers and meter cells are the tokens' colors`(scheme: ColorScheme) throws {
        let view = GlancePreviewContent.firstRun()
        let rects = FrameCheck.rects(of: view, scheme: scheme)
        let pixels = try #require(Pixels(ReferenceImages.render(view, scheme: scheme)))
        let header = try #require(rects["header"])
        let tile = try #require(rects["tile.0"])
        let middle = try #require(rects["middle"])
        let footer = try #require(rects["footer"])
        let meter = try #require(rects["header.meter"])

        expectFill(pixels, at: CGPoint(x: header.maxX - 4, y: header.midY), rgba(.surface0, scheme), "header")
        expectFill(pixels, at: CGPoint(x: tile.maxX - 4, y: tile.minY + 3), rgba(.surface1, scheme), "strip")
        expectFill(pixels, at: CGPoint(x: middle.maxX - 4, y: middle.minY + 4), rgba(.surface1, scheme), "block")
        expectFill(pixels, at: CGPoint(x: footer.minX + 4, y: footer.midY), rgba(.surface0, scheme), "footer")
        // The 1 pt lines under the header and the strip, and between the first two tiles.
        expectFill(pixels, at: CGPoint(x: 200, y: header.maxY), rgba(.line, scheme), "line under the header")
        expectFill(pixels, at: CGPoint(x: 200, y: tile.maxY), rgba(.line, scheme), "line under the strip")
        expectFill(pixels, at: CGPoint(x: tile.maxX, y: tile.minY + 4), rgba(.line, scheme), "line between tiles")
        // The meter at 32 pt: cells of 6 pt from (1, 1), 8 pt apart. CPU's first cell is lit, its last is not.
        let lit = CGPoint(x: meter.minX + 3, y: meter.minY + 3)
        let unlit = CGPoint(x: meter.minX + 1 + 3 * 8 + 2, y: meter.minY + 3)
        expectFill(pixels, at: lit, rgba(.cellOn, scheme), "a lit cell")
        expectFill(pixels, at: unlit, over(.cellOff, .surface0, scheme), "an unlit cell")
    }

    // MARK: Sparklines

    /// A flat line at 63/128 of a 16 pt sparkline has its center at 8.125 pt: 16.25 px at 2×. A 1.25 pt stroke
    /// (2.5 px) then covers pixel rows 15 and 16 whole and half of row 17; a 1.75 pt stroke (3.5 px) covers rows 15
    /// to 17 whole and half of row 14. One row out from the middle says which width was drawn.
    private static let midValue = 63.0 / 128

    /// A flat line at 111/128: center at 4.25 px, rows 3 and 4 covered whole at either width.
    private static let highValue = 111.0 / 128

    private func flat(_ value: Double) -> VitalMetric {
        let window = GlanceSamples.firstRun.window
        let series = VitalSeries(readInterval: nil, points: [
            VitalPoint(time: window.start, reading: .known(value)),
            VitalPoint(time: window.end, reading: .known(value)),
        ])
        return VitalMetric(unit: .fraction, availability: .available, series: series)
    }

    /// A sparkline 70 × 16 on `surface-1`, centered in the 348 pt frame: its left edge at 139 pt.
    private func sparkline(_ metrics: [VitalMetric], increasedContrast: Bool = false) -> some View {
        Sparkline(metrics, window: GlanceSamples.firstRun.window, scale: .fraction)
            .frame(width: 70, height: 16)
            .background(SightColor.surface1)
            .environment(\.sightIncreasedContrast, increasedContrast)
    }

    @Test(arguments: [ColorScheme.light, .dark], [false, true])
    func `a sparkline is stroked in ink-3, at its width for the contrast setting`(
        scheme: ColorScheme,
        increasedContrast: Bool
    ) throws {
        let view = sparkline([flat(Self.midValue)], increasedContrast: increasedContrast)
        let pixels = try #require(Pixels(ReferenceImages.render(view, scheme: scheme)))
        let column = pixels.width / 2
        let ink = mix(.ink3, .surface1, coverage: 1, scheme)
        let half = mix(.ink3, .surface1, coverage: 0.5, scheme)
        let surface = rgba(.surface1, scheme)
        let width = increasedContrast ? "1.75" : "1.25"
        expectPixel(pixels, column: column, row: 16, ink, "the middle of a \(width) pt stroke")
        expectPixel(pixels, column: column, row: 17, increasedContrast ? ink : half, "below the middle, \(width) pt")
        expectPixel(
            pixels,
            column: column,
            row: 14,
            increasedContrast ? half : surface,
            "above the middle, \(width) pt"
        )
        expectPixel(pixels, column: column, row: 4, surface, "well above the stroke")
    }

    /// The second line (sent data) is dashed 3 on, 2 off from its start; round caps take 0.625 pt into each gap, so
    /// along its middle each 5 pt holds one stretch closer to the surface than to the ink. The first line has none.
    @Test(arguments: [ColorScheme.light, .dark])
    func `the second line is dashed and the first is solid`(scheme: ColorScheme) throws {
        let view = sparkline([flat(Self.highValue), flat(Self.midValue)])
        let pixels = try #require(Pixels(ReferenceImages.render(view, scheme: scheme)))
        let (ink, surface) = (mix(.ink3, .surface1, coverage: 1, scheme), rgba(.surface1, scheme))
        let isLight = { (pixel: [Int]) -> Bool in
            let distance = { (other: [Int]) in zip(pixel.prefix(3), other).map { ($0 - $1) * ($0 - $1) }.reduce(0, +) }
            return distance(surface) < distance(ink)
        }
        // From 5 pt to 55 pt along the line: ten dash periods.
        let columns = (139 + 5) * 2 ..< (139 + 55) * 2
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
        #expect(gaps(4) == 0, "the first line is solid")
        #expect(gaps(16) == 10, "the second line has a gap every 5 pt")
        // Inside a dash, 1.5 pt from its start, the stroke covers whole pixels.
        expectPixel(pixels, column: (139 + 6) * 2 + 3, row: 16, ink, "inside a dash")
    }

    // MARK: Increase Contrast

    /// Increase Contrast's three changes: sparklines take `stroke-sparkline-contrast` (above) and quiet buttons gain a
    /// `line-strong` outline (here), both through Sight's own switch, which a test can set; unlit meter cells take
    /// their 40 percent `cell-off` from the asset catalog, which only an app running with the setting on can load,
    /// so `ColorSetTests` checks that color set against `tokens.json`.
    @Test(arguments: [ColorScheme.light, .dark], [false, true])
    func `a quiet button has an outline only with Increase Contrast`(
        scheme: ColorScheme,
        increasedContrast: Bool
    ) throws {
        let view = GlanceFooter(onPauseAgents: {}, onOpenApp: {})
            .background(SightColor.surface0)
            .environment(\.sightIncreasedContrast, increasedContrast)
        let rects = FrameCheck.rects(of: view, scheme: scheme)
        let button = try #require(rects["footer.pauseAgents"])
        let pixels = try #require(Pixels(ReferenceImages.render(view, scheme: scheme)))
        // The 1 pt border's inner pixel at 2×, halfway down the straight left side; then a point inside, unfilled.
        let row = Int(button.midY * 2)
        let border = increasedContrast ? over(.lineStrong, .surface0, scheme) : rgba(.surface0, scheme)
        expectPixel(pixels, column: Int(button.minX * 2) + 1, row: row, border, "the quiet button's left edge")
        expectPixel(pixels, column: Int(button.minX * 2) + 6, row: row, rgba(.surface0, scheme), "inside the button")
    }

    // MARK: Text

    /// A run of text, the token it is drawn in, and the surface under it.
    private struct TextPart {
        let name: String
        let token: ColorToken
        let background: ColorToken
    }

    /// The pixel in a rectangle (in points) farthest from a background color, at 2×.
    private func mostInked(_ pixels: Pixels, in rect: CGRect, background: [Int]) -> (column: Int, row: Int) {
        let distance = { (column: Int, row: Int) -> Int in
            let pixel = pixels[column, row] ?? background
            return zip(pixel.prefix(3), background).map { ($0 - $1) * ($0 - $1) }.reduce(0, +)
        }
        let rows = Int(rect.minY * 2) ..< Int(rect.maxY * 2)
        let columns = Int(rect.minX * 2) ..< Int(rect.maxX * 2)
        let positions = rows.flatMap { row in columns.map { (column: $0, row: row) } }
        return positions.max { distance($0.column, $0.row) < distance($1.column, $1.row) } ?? (0, 0)
    }

    /// Text is sampled at its most inked pixel, the one farthest from its background: at 2× every glyph used here
    /// has a stem that covers whole pixels, and a whole pixel is the token's color on any release.
    @Test(arguments: [ColorScheme.light, .dark])
    func `text is drawn in its token's color`(scheme: ColorScheme) throws {
        let view = GlanceVitalsView(
            model: GlanceSamples.calm,
            onPauseAgents: {},
            onOpenApp: {},
            accessory: { EmptyView() }
        )
        let rects = FrameCheck.rects(of: view, scheme: scheme)
        let pixels = try #require(Pixels(ReferenceImages.render(view, scheme: scheme)))
        let parts = [
            TextPart(name: "header.sentence", token: .ink, background: .surface0),
            TextPart(name: "header.detail", token: .ink2, background: .surface0),
            TextPart(name: "tile.0.label", token: .ink3, background: .surface1),
            TextPart(name: "tile.0.value", token: .ink, background: .surface1),
            TextPart(name: "footer.openApp", token: .ink, background: .surface1),
        ]
        for part in parts {
            let rect = try #require(rects[part.name], "\(part.name) was not laid out")
            let inked = mostInked(pixels, in: rect, background: rgba(part.background, scheme))
            let expected = over(part.token, part.background, scheme)
            expectPixel(pixels, column: inked.column, row: inked.row, expected, part.name)
        }
    }
}
