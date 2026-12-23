// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// Fills of the network dropdown against the color tokens, in light and dark: the surfaces, the lines between the
/// regions, the color of text, and the two lines of the chart, the first solid and the second dashed. Each is sampled
/// where nothing else is drawn, every channel within 2 of 255 (views.md §5.1). That nothing animates is checked by
/// drawing the view twice.
@MainActor
struct NetworkDropdownFillTests {
    private func drawn(_ view: some View, _ scheme: ColorScheme) throws -> ([String: CGRect], Pixels) {
        let whole = view.environment(\.dropdownHeightLimit, .infinity)
        let rects = FrameCheck.rects(of: whole, scheme: scheme)
        return try (rects, #require(Pixels(ReferenceImages.render(whole, scheme: scheme))))
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `the surfaces and the lines between them are the tokens' colors`(scheme: ColorScheme) throws {
        let (rects, pixels) = try drawn(NetworkDropdownPreviewContent.network(), scheme)
        let header = try #require(rects["header"])
        let chart = try #require(rects["chart"])
        let address = try #require(rects["privateAddress"])
        let note = try #require(rects["note"])
        let footer = try #require(rects["footer"])

        expectFill(pixels, at: CGPoint(x: header.midX, y: header.minY + 4), rgba(.surface0, scheme), "header")
        expectFill(pixels, at: CGPoint(x: chart.maxX - 4, y: chart.minY + 4), rgba(.surface1, scheme), "chart")
        expectFill(pixels, at: CGPoint(x: address.midX, y: address.minY + 3), rgba(.surface1, scheme), "address row")
        expectFill(pixels, at: CGPoint(x: note.maxX - 4, y: note.minY + 3), rgba(.surface1, scheme), "note")
        expectFill(pixels, at: CGPoint(x: footer.minX + 4, y: footer.minY + 4), rgba(.surface0, scheme), "footer")
        for (name, bottom) in [
            ("header", header.maxY), ("chart", chart.maxY), ("address row", address.maxY), ("note", note.maxY),
        ] {
            expectFill(pixels, at: CGPoint(x: 200, y: bottom), rgba(.line, scheme), "line under the \(name)")
        }
        // The chart's grid, a middle line 1 pt thick, as A7a's.
        let plot = try #require(rects["chart.plot"])
        let grid = CGPoint(x: plot.minX + 2, y: plot.minY + DropdownLayout.chartHeight / 2 - 0.5)
        expectFill(pixels, at: grid, over(.line, .surface1, scheme), "the grid's middle line")
    }

    /// Text is sampled at its most inked pixel (see `GlanceFillTests`): each part's name, the token its text is in, and
    /// the surface under it.
    @Test(arguments: [ColorScheme.light, .dark])
    func `text is drawn in its token's color`(scheme: ColorScheme) throws {
        let (rects, pixels) = try drawn(NetworkDropdownPreviewContent.states(), scheme)
        let parts: [String: (text: ColorToken, under: ColorToken)] = [
            "header.title": (.ink, .surface0),
            "header.detail": (.ink2, .surface0),
            "header.received": (.ink, .surface0),
            "header.sent": (.ink, .surface0),
            "chart.title": (.ink2, .surface1),
            "privateAddress.label": (.ink2, .surface1),
            "note": (.ink2, .surface1),
        ]
        for (name, colors) in parts.sorted(by: { $0.key < $1.key }) {
            let rect = try #require(rects[name], "\(name) was not laid out")
            let inked = mostInked(pixels, in: rect, background: rgba(colors.under, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, over(colors.text, colors.under, scheme), name)
        }
    }

    /// The address in `ink`, in the row's `data-small`; "None" the same.
    @Test(arguments: [ColorScheme.light, .dark])
    func `an address and None are in ink`(scheme: ColorScheme) throws {
        for model in [NetworkDropdownSamples.network, NetworkDropdownSamples.noAddress] {
            let (rects, pixels) = try drawn(NetworkDropdownPreviewContent.other(model), scheme)
            let value = try #require(rects["privateAddress.value"])
            let inked = mostInked(pixels, in: value, background: rgba(.surface1, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, over(.ink, .surface1, scheme), "the value")
        }
    }

    /// Before the facts are read, a block in `surface-3` in the address's place, never a word.
    @Test(arguments: [ColorScheme.light, .dark])
    func `an address not read yet is a block`(scheme: ColorScheme) throws {
        let (rects, pixels) = try drawn(NetworkDropdownPreviewContent.states(), scheme)
        let value = try #require(rects["privateAddress.value"])
        expectFill(pixels, at: CGPoint(x: value.midX, y: value.midY), over(.surface3, .surface1, scheme), "the block")
    }

    /// Facts that cannot be read here are a quiet word in `ink-3`, in the address's place: never "None", which is the
    /// address's own `data-small` in `ink` and says the facts were read and hold none.
    @Test(arguments: [ColorScheme.light, .dark])
    func `facts that cannot be read are a quiet word and not None`(scheme: ColorScheme) throws {
        let (rects, pixels) = try drawn(NetworkDropdownPreviewContent.other(NetworkDropdownSamples.unavailable), scheme)
        let value = try #require(rects["privateAddress.value"])
        let inked = mostInked(pixels, in: value, background: rgba(.surface1, scheme))
        expectPixel(pixels, column: inked.column, row: inked.row, over(.ink3, .surface1, scheme), "Unavailable")
    }

    // MARK: A rate with no value is never a zero

    /// The width of a run of text in a type style, at 1×.
    private func width(_ view: some View) -> CGFloat {
        let renderer = HostedProcess.renderer(of: view.fixedSize().modifier(FixedRendering(scheme: .light)))
        renderer.scale = 1
        return CGFloat(renderer.cgImage?.width ?? .max)
    }

    /// Received not read yet is a block after its arrow, and sent unavailable is a word in `micro`, `ink-3`: neither is
    /// "0 bytes/s". After its arrow the received line is the block's 36 pt in `surface-3` and nothing else; after its
    /// arrow the sent line holds only `ink-3`, where a number would be in `ink`.
    @Test(arguments: [ColorScheme.light, .dark])
    func `a rate with no value is not drawn as zero`(scheme: ColorScheme) throws {
        let model = NetworkDropdownSamples.rateStates
        #expect(model.received.state(at: model.now) == .notReadYet)
        #expect(model.sent.state(at: model.now) == .unavailable(.notOnThisMac))
        let (rects, pixels) = try drawn(NetworkDropdownPreviewContent.other(model), scheme)
        let received = try #require(rects["header.received"])
        let sent = try #require(rects["header.sent"])
        let arrow = width(Text(verbatim: "\u{2193} ").sightType(.bodyStrong))

        expectRect(rects, "header.received", width: arrow + GlanceLayout.placeholderBlock.width, tolerance: 1)
        let block = CGPoint(x: received.maxX - GlanceLayout.placeholderBlock.width / 2, y: received.midY)
        expectFill(pixels, at: block, over(.surface3, .surface0, scheme), "the block")

        let afterArrow = CGRect(
            x: sent.minX + arrow + 1,
            y: sent.minY,
            width: sent.width - arrow - 1,
            height: sent.height
        )
        let inked = mostInked(pixels, in: afterArrow, background: rgba(.surface0, scheme))
        expectPixel(pixels, column: inked.column, row: inked.row, over(.ink3, .surface0, scheme), "the word")
        #expect(abs(sent.width - arrow - width(Text(verbatim: "Unavailable").sightType(.micro))) <= 1.5, "the word")
    }

    // MARK: The chart's two lines

    /// A metric read every five seconds over the hour, always at one value.
    private func flat(_ value: Double) -> VitalMetric {
        let now = NetworkDropdownSamples.now
        let points = (0 ... 720).map {
            VitalPoint(time: now.addingTimeInterval(Double($0 * 5 - 3600)), reading: .known(value))
        }
        return VitalMetric(
            unit: .bytesPerSecond,
            availability: .available,
            series: VitalSeries(readInterval: 5, points: points)
        )
    }

    /// The row of pixels at 2× in the plot with the most pixels near a color, which is the middle of a flat line in it,
    /// and how many pixels of that row are near it.
    private func middleRow(of color: [Int], in pixels: Pixels, plot: CGRect) -> (row: Int, count: Int) {
        let columns = Int(plot.minX * 2) ..< Int(plot.maxX * 2)
        let rows = Int(plot.minY * 2) ..< Int(plot.maxY * 2)
        let near = { (pixel: [Int]) in zip(pixel.prefix(3), color.prefix(3)).allSatisfy { abs($0 - $1) <= 3 } }
        let counts = rows.map { row in
            (row, columns.filter { column in pixels[column, row].map(near) ?? false }.count)
        }
        let widest = counts.max { $0.1 < $1.1 }
        return (widest?.0 ?? 0, widest?.1 ?? 0)
    }

    /// The stretches along a row, between two columns, that are nearer the surface than the ink: where a dashed line
    /// has no dash.
    private func gaps(along row: Int, in pixels: Pixels, columns: Range<Int>, ink: [Int], surface: [Int]) -> Int {
        let distance = { (pixel: [Int], color: [Int]) in
            zip(pixel.prefix(3), color.prefix(3)).map { ($0 - $1) * ($0 - $1) }.reduce(0, +)
        }
        var runs = 0
        var inGap = false
        for column in columns {
            guard let pixel = pixels[column, row] else { continue }
            let bare = distance(pixel, surface) < distance(pixel, ink)
            if bare, !inGap {
                runs += 1
            }
            inGap = bare
        }
        return runs
    }

    /// The received line is solid and the sent line is dashed, so two lines differ by more than color (screen-spec
    /// A7). Along the middle of a line, a stretch of 50 pt holds ten gaps in the dashed one and none in the solid one.
    @Test(arguments: [ColorScheme.light, .dark])
    func `the received line is solid and the sent line is dashed`(scheme: ColorScheme) throws {
        let model = NetworkDropdownSamples.dropdown(
            ports: .known([]),
            received: flat(4_000_000),
            sent: flat(1_000_000)
        )
        let (rects, pixels) = try drawn(NetworkDropdownPreviewContent.other(model), scheme)
        let plot = try #require(rects["chart.plot"])
        let surface = rgba(.surface1, scheme)
        let start = Int((plot.minX + 100) * 2)
        let columns = start ..< start + 100
        for (line, color, expected) in [("received", ColorToken.viz1, 0 ... 0), ("sent", .viz2, 9 ... 11)] {
            let ink = over(color, .surface1, scheme)
            let (row, drawn) = middleRow(of: ink, in: pixels, plot: plot)
            #expect(drawn > 100, "the \(line) line is drawn in its token's color: \(drawn) pixels of its row")
            let count = gaps(along: row, in: pixels, columns: columns, ink: ink, surface: surface)
            #expect(expected.contains(count), "the \(line) line has \(count) gaps in 50 pt, expected \(expected)")
        }
    }

    // MARK: Nothing animates

    /// Nothing in the view depends on the time, an animation, the pointer or a load that ends later. Drawn by Core
    /// Graphics: on the GPU, two drawings differ when the GPU's warm-up ends between them (`ReferenceImages.Drawing`).
    @Test(arguments: [ColorScheme.light, .dark])
    func `drawing the same view twice gives the same pixels`(scheme: ColorScheme) throws {
        let views = [AnyView(NetworkDropdownPreviewContent.network()), AnyView(NetworkDropdownPreviewContent.states())]
        for view in views {
            let whole = view.environment(\.dropdownHeightLimit, .infinity)
            let first = try ReferenceImages.image(
                of: GlancePreviewFrame(scheme: scheme) { whole },
                drawing: .coreGraphics
            )
            let second = try ReferenceImages.image(
                of: GlancePreviewFrame(scheme: scheme) { whole },
                drawing: .coreGraphics
            )
            let comparison = Comparison(first, second)
            #expect(try !#require(Pixels(first)).isUniform, "nothing was drawn")
            #expect(comparison.sameSize)
            #expect(comparison.largestDifference == 0)
        }
    }
}
