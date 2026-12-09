// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Solid fills of Glance against the color tokens, in light and dark: surfaces, dividers, meter cells and a
/// sparkline's stroke, each sampled where nothing else is drawn. Every channel within 2 of 255. No text is sampled,
/// so this holds on any Mac.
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

    @Test(arguments: [ColorScheme.light, .dark])
    func `a sparkline is stroked in ink-3`(scheme: ColorScheme) throws {
        // A flat line at half height: at 2×, its 2.5 px stroke covers the two pixel rows around 16 completely.
        let flat = VitalSeries(readInterval: nil, points: [
            VitalPoint(time: GlanceSamples.now.addingTimeInterval(-60), reading: .known(0.5)),
            VitalPoint(time: GlanceSamples.now, reading: .known(0.5)),
        ])
        let window = GlanceSamples.firstRun.window
        let metric = VitalMetric(unit: .fraction, availability: .available, series: flat)
        let view = Sparkline([metric], window: window, scale: .fraction)
            .frame(width: 70, height: 16)
            .background(SightColor.surface1)
        let pixels = try #require(Pixels(ReferenceImages.render(view, scheme: scheme)))
        let middle = CGFloat(pixels.width) / 4 // the centered view's middle, in points
        expectFill(pixels, at: CGPoint(x: middle, y: 7.5), rgba(.ink3, scheme), "the stroke, above its center")
        expectFill(pixels, at: CGPoint(x: middle, y: 8), rgba(.ink3, scheme), "the stroke, below its center")
        expectFill(pixels, at: CGPoint(x: middle, y: 2), rgba(.surface1, scheme), "above the stroke")
    }
}
