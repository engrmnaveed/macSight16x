// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// Fills of the disk dropdown against the color tokens, in light and dark: the surfaces and the lines between regions,
/// a volume's bar and its track, the legend's keys, and the color of text. Each is sampled where nothing else is drawn,
/// every channel within 2 of 255 (views.md §5.1). The bar is the used share of its volume, checked at the pixel where
/// the share ends.
@MainActor
struct DiskDropdownFillTests {
    private typealias Fixture = DiskDropdownFixture

    private func drawn(_ view: some View, _ scheme: ColorScheme) throws -> ([String: CGRect], Pixels) {
        let whole = view.environment(\.dropdownHeightLimit, .infinity)
        let rects = FrameCheck.rects(of: whole, scheme: scheme)
        return try (rects, #require(Pixels(ReferenceImages.render(whole, scheme: scheme))))
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `the surfaces and the lines between regions are the tokens' colors`(scheme: ColorScheme) throws {
        let (rects, pixels) = try drawn(DiskDropdownPreviewContent.disk(), scheme)
        let header = try #require(rects["header"])
        let chart = try #require(rects["chart"])
        let first = try #require(rects["volume.0"])
        let rates = try #require(rects["rates"])
        expectFill(pixels, at: CGPoint(x: header.midX, y: header.minY + 4), rgba(.surface0, scheme), "header")
        expectFill(pixels, at: CGPoint(x: chart.maxX - 4, y: chart.minY + 4), rgba(.surface1, scheme), "chart")
        expectFill(pixels, at: CGPoint(x: 200, y: header.maxY), rgba(.line, scheme), "line under the header")
        expectFill(pixels, at: CGPoint(x: 200, y: chart.maxY), rgba(.line, scheme), "line under the chart")
        expectFill(pixels, at: CGPoint(x: 200, y: first.minY + 3), rgba(.surface1, scheme), "the first volume")
        // The line between two volumes, and the one along the top of the rates (inside their row).
        expectFill(pixels, at: CGPoint(x: 200, y: first.maxY), rgba(.line, scheme), "line between the volumes")
        expectFill(pixels, at: CGPoint(x: 200, y: rates.minY), rgba(.line, scheme), "line above the rates")
    }

    /// A volume's bar is its used share, from the left: just inside where the share ends it is the fill, just outside
    /// it is the track. A full bar is all fill and an empty one all track.
    @Test(arguments: [ColorScheme.light, .dark])
    func `a bar is filled as far as the volume is used`(scheme: ColorScheme) throws {
        let volumes = [
            Fixture.volume("Used", instance: "1", startup: true, free: 412e9, total: .known(994_000_000_000)),
            Fixture.volume("Backup", instance: "2", free: 1.2e12, total: .known(2_000_000_000_000)),
            Fixture.volume("Full", instance: "3", free: 0, total: .known(500_000_000_000)),
            Fixture.volume("Empty", instance: "4", free: 500e9, total: .known(500_000_000_000)),
        ]
        // In the order the volumes are shown: the startup volume, then by name: Backup, Empty, Full.
        let shares: [Double] = [582.0 / 994.0, 0.4, 0, 1]
        let (rects, pixels) = try drawn(DiskDropdownView(Fixture.dropdown(volumes)), scheme)
        for (index, share) in shares.enumerated() {
            let bar = try #require(rects["volume.\(index).bar"], "the bar of volume \(index)")
            let end = bar.minX + share * bar.width
            let filled = over(.ink3, .surface3, scheme)
            let track = over(.surface3, .surface1, scheme)
            expectFill(pixels, at: CGPoint(x: bar.minX + 3, y: bar.midY), share > 0 ? filled : track, "start \(index)")
            if share > 0 {
                expectFill(pixels, at: CGPoint(x: end - 3, y: bar.midY), filled, "inside the share of \(index)")
            }
            if share < 1 {
                expectFill(pixels, at: CGPoint(x: end + 3, y: bar.midY), track, "outside the share of \(index)")
                expectFill(pixels, at: CGPoint(x: bar.maxX - 4, y: bar.midY), track, "end of the track \(index)")
            } else {
                expectFill(pixels, at: CGPoint(x: bar.maxX - 4, y: bar.midY), filled, "the full bar's end")
            }
        }
    }

    /// A volume not read yet, and a write rate not read yet, are blocks in `surface-3`: not text, and not a size. The
    /// checks do not depend on the macOS release the references were drawn on.
    @Test(arguments: [ColorScheme.light, .dark])
    func `what is not read yet is a block and not a size`(scheme: ColorScheme) throws {
        let (rects, pixels) = try drawn(DiskDropdownPreviewContent.diskStates(), scheme)
        for name in ["volume.2.line", "rate.1.value"] {
            let rect = try #require(rects[name], "\(name) was not laid out")
            // The block is solid along its middle: text would be mostly the surface between its strokes.
            for share in [0.25, 0.5, 0.75] {
                let point = CGPoint(x: rect.minX + share * rect.width, y: rect.midY)
                expectFill(pixels, at: point, over(.surface3, .surface1, scheme), "\(name) at \(share)")
            }
        }
    }

    /// The legend's keys are the chart's lines: the first solid in `viz-1`, the second dashed in `viz-2`, in the
    /// chart's
    /// legend and again beside the rates.
    @Test(arguments: [ColorScheme.light, .dark])
    func `the legend's keys are the chart's colors`(scheme: ColorScheme) throws {
        let (rects, pixels) = try drawn(DiskDropdownPreviewContent.disk(), scheme)
        let read = try #require(rects["chart.key.0"])
        let rates = try #require(rects["rates"])
        // The key's line is the first 14 pt of the key, 2 pt tall, across its middle.
        let key = CGPoint(x: read.minX + 5, y: read.midY)
        let inked = mostInked(
            pixels,
            in: CGRect(x: key.x, y: key.y - 2, width: 4, height: 4),
            background: rgba(.surface1, scheme)
        )
        expectPixel(pixels, column: inked.column, row: inked.row, over(.viz1, .surface1, scheme), "the read key")
        let rateKey = CGPoint(x: 12 + 5, y: rates.midY)
        let rateInked = mostInked(
            pixels,
            in: CGRect(x: rateKey.x, y: rateKey.y - 2, width: 4, height: 4),
            background: rgba(.surface1, scheme)
        )
        expectPixel(
            pixels,
            column: rateInked.column,
            row: rateInked.row,
            over(.viz1, .surface1, scheme),
            "the read key in the rates"
        )
    }

    /// A row of top users has no bar: where its track would run, the row is the surface. Memory's row, which has a
    /// bar, shows the same place is not the surface there.
    @Test(arguments: [ColorScheme.light, .dark])
    func `a row of top users has no bar`(scheme: ColorScheme) throws {
        let background = rgba(.surface1, scheme)
        // The first row's middle, between the name and the figure, where a 64 pt bar would be.
        let region = { (rects: [String: CGRect], pixels: Pixels) throws -> [[Int]] in
            let top = try #require(rects["topUsers"])
            let middle = top.minY + 26 + 14
            return (190 ..< 230).flatMap { column in
                (-3 ... 2).compactMap { pixels[column * 2, Int((middle + CGFloat($0)) * 2)] }
            }
        }
        let disk = try drawn(DiskDropdownPreviewContent.disk(), scheme)
        let diskPixels = try region(disk.0, disk.1)
        #expect(!diskPixels.isEmpty)
        #expect(
            diskPixels.allSatisfy { zip($0.prefix(3), background).allSatisfy { abs($0 - $1) <= 2 } },
            "a bar was drawn"
        )
        let memory = try drawn(DropdownPreviewContent.memory(), scheme)
        let memoryPixels = try region(memory.0, memory.1)
        #expect(
            memoryPixels.contains { pixel in !zip(pixel.prefix(3), background).allSatisfy { abs($0 - $1) <= 2 } },
            "the same place in a list with bars is not the surface"
        )
    }

    /// Text is sampled at its most inked pixel (see `GlanceFillTests`).
    @Test(arguments: [ColorScheme.light, .dark])
    func `text is drawn in its token's color`(scheme: ColorScheme) throws {
        let (rects, pixels) = try drawn(DiskDropdownPreviewContent.disk(), scheme)
        // Each part's name, the token its text is in, and the surface under it.
        let parts: [String: (text: ColorToken, under: ColorToken)] = [
            "header.title": (.ink, .surface0),
            "header.detail": (.ink2, .surface0),
            "header.value": (.ink, .surface0),
            "chart.title": (.ink2, .surface1),
            "volume.0.name": (.ink, .surface1),
            "volume.0.line": (.ink2, .surface1),
            "volume.1.external": (.ink3, .surface1),
        ]
        for (name, colors) in parts.sorted(by: { $0.key < $1.key }) {
            let rect = try #require(rects[name], "\(name) was not laid out")
            let inked = mostInked(pixels, in: rect, background: rgba(colors.under, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, over(colors.text, colors.under, scheme), name)
        }
    }
}
