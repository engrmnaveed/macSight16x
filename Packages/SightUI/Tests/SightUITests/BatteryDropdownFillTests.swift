// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// Fills of the battery dropdown against the color tokens, in light and dark: the surfaces, the lines between regions
/// and the chart's grid, the chart's line on its fixed scale of 0 to 100 percent, the color of text, and that nothing
/// in it depends on time. Each is sampled where nothing else is drawn, every channel within 2 of 255 (views.md §5.1).
@MainActor
struct BatteryDropdownFillTests {
    private func drawn(_ view: some View, _ scheme: ColorScheme) throws -> ([String: CGRect], Pixels) {
        let whole = view.environment(\.dropdownHeightLimit, .infinity)
        let rects = FrameCheck.rects(of: whole, scheme: scheme)
        return try (rects, #require(Pixels(ReferenceImages.render(whole, scheme: scheme))))
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `the surfaces and lines are the tokens' colors`(scheme: ColorScheme) throws {
        let (rects, pixels) = try drawn(BatteryPreviewContent.battery(), scheme)
        let header = try #require(rects["header"])
        let chart = try #require(rects["chart"])
        let plot = try #require(rects["chart.plot"])
        let breakdown = try #require(rects["breakdown"])
        let second = try #require(rects["breakdown.1"])
        let users = try #require(rects["topUsers"])

        expectFill(pixels, at: CGPoint(x: header.midX, y: header.minY + 4), rgba(.surface0, scheme), "header")
        expectFill(pixels, at: CGPoint(x: chart.maxX - 4, y: chart.minY + 4), rgba(.surface1, scheme), "chart")
        expectFill(pixels, at: CGPoint(x: breakdown.maxX - 4, y: breakdown.minY + 4), rgba(.surface1, scheme), "rows")
        expectFill(pixels, at: CGPoint(x: users.maxX - 4, y: users.minY + 4), rgba(.surface1, scheme), "top users")
        expectFill(pixels, at: CGPoint(x: 200, y: header.maxY), rgba(.line, scheme), "line under the header")
        expectFill(pixels, at: CGPoint(x: 200, y: chart.maxY), rgba(.line, scheme), "line under the chart")
        expectFill(pixels, at: CGPoint(x: 200, y: breakdown.maxY), rgba(.line, scheme), "line under the rows")
        // Each row after the first has a line along its top, inside its 28 pt; the first has none (A7e).
        expectFill(pixels, at: CGPoint(x: 200, y: second.minY), over(.line, .surface1, scheme), "line between rows")
        expectFill(pixels, at: CGPoint(x: 200, y: breakdown.minY), over(.surface1, .surface1, scheme), "no line on top")
        // The grid's middle line: 1 pt centered on the chart's half height.
        let grid = CGPoint(x: plot.minX + 2, y: plot.minY + DropdownLayout.chartHeight / 2 - 0.5)
        expectFill(pixels, at: grid, over(.line, .surface1, scheme), "the grid's middle line")
    }

    // MARK: The chart's fixed scale

    /// A charge flat at a share for the whole hour.
    private func hour(at share: Double) -> VitalMetric {
        let points = (0 ... 720).map { step in
            VitalPoint(time: VitalsFixture.now.addingTimeInterval(Double(step * 5 - 3600)), reading: .known(share))
        }
        let series = VitalSeries(readInterval: 5, points: points)
        return VitalMetric(unit: .fraction, availability: .available, series: series)
    }

    /// The line sits where its share says on a scale of 0 to 100 percent, whatever the data: a line at 40% is 60% of
    /// the way down the 72 pt plot, one at 80% a fifth of the way, and neither moves with what else the hour held.
    @Test(arguments: [ColorScheme.light, .dark], [0.4, 0.8, 0.95, 0.1])
    func `the line is drawn on a scale of zero to a hundred percent`(scheme: ColorScheme, share: Double) throws {
        let model = BatteryDropdown(
            charge: hour(at: share),
            state: .onBattery,
            timeToEmpty: .known(18720),
            topUsers: .unknown(.notReported),
            now: VitalsFixture.now
        )
        let (rects, pixels) = try drawn(BatteryDropdownView(model, onBack: {}), scheme)
        let plot = try #require(rects["chart.plot"])
        let expected = plot.minY + DropdownLayout.chartHeight * (1 - share)
        let window = CGRect(x: plot.midX, y: expected - 4, width: 24, height: 8)
        let inked = mostInked(pixels, in: window, background: rgba(.surface1, scheme))
        let row = CGFloat(inked.row) / 2
        #expect(abs(row - expected) <= 1, "the line is at \(row) pt, a share of \(share) is at \(expected)")
        // `ink-3`, solid, over the chart's surface: a whole-Mac line is neutral (screen-spec A7; the frame's `.sn`).
        expectPixel(pixels, column: inked.column, row: inked.row, over(.ink3, .surface1, scheme), "the charge's line")
    }

    /// The legend's key draws the charge's line as the chart does: neutral, in `ink-3`, solid.
    @Test(arguments: [ColorScheme.light, .dark])
    func `the charge's key is the neutral line`(scheme: ColorScheme) throws {
        #expect(ChartLine.neutral.color == SightColor.ink3)
        #expect(ChartLine.neutral.dash.isEmpty)
        #expect(ChartLine.neutral.barFill == .neutral)
        let (rects, pixels) = try drawn(BatteryPreviewContent.battery(), scheme)
        let key = try #require(rects["chart.key.0"])
        let line = CGRect(x: key.minX + 2, y: key.midY - 2, width: DropdownLayout.keyLine.width - 4, height: 4)
        let inked = mostInked(pixels, in: line, background: rgba(.surface1, scheme))
        expectPixel(pixels, column: inked.column, row: inked.row, over(.ink3, .surface1, scheme), "the key's line")
    }

    /// The line is the whole hour: it starts at the plot's left edge, at the 94% the hour began with, and reaches its
    /// right edge, which is now, at the 78% the header shows.
    @Test(arguments: [ColorScheme.light, .dark])
    func `the line reaches both edges of the hour`(scheme: ColorScheme) throws {
        let (rects, pixels) = try drawn(BatteryPreviewContent.battery(), scheme)
        let plot = try #require(rects["chart.plot"])
        for (across, share) in [(plot.minX + 3, 0.94), (plot.maxX - 3, 0.78)] {
            let down = plot.minY + DropdownLayout.chartHeight * (1 - share)
            let inked = mostInked(
                pixels,
                in: CGRect(x: across, y: down - 3, width: 2, height: 6),
                background: rgba(.surface1, scheme)
            )
            let color = over(.ink3, .surface1, scheme)
            expectPixel(pixels, column: inked.column, row: inked.row, color, "the line at \(across)")
            #expect(abs(CGFloat(inked.row) / 2 - down) <= 1.5, "the line at \(across) is where \(share) puts it")
        }
    }

    // MARK: Text

    /// Text is sampled at its most inked pixel (see `GlanceFillTests`).
    @Test(arguments: [ColorScheme.light, .dark])
    func `text is drawn in its token's color`(scheme: ColorScheme) throws {
        let (rects, pixels) = try drawn(BatteryPreviewContent.battery(), scheme)
        // Each part's name, the token its text is in, and the surface under it.
        let parts: [String: (text: ColorToken, under: ColorToken)] = [
            "header.title": (.ink, .surface0),
            "header.detail": (.ink2, .surface0),
            "header.value": (.ink, .surface0),
            "chart.title": (.ink2, .surface1),
            "breakdown.time.label": (.ink2, .surface1),
            "breakdown.time.value": (.ink, .surface1),
            "breakdown.maximumCapacity.label": (.ink2, .surface1),
            "breakdown.maximumCapacity.value": (.ink, .surface1),
            "breakdown.condition.value": (.ink, .surface1),
        ]
        for (name, colors) in parts.sorted(by: { $0.key < $1.key }) {
            let rect = try #require(rects[name], "\(name) was not laid out")
            let inked = mostInked(pixels, in: rect, background: rgba(colors.under, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, over(colors.text, colors.under, scheme), name)
        }
    }

    /// A time still being estimated is quiet text in `ink-3`, as every value without a reading is; a maximum capacity
    /// not read yet is a block in `surface-3`, never a zero.
    @Test(arguments: [ColorScheme.light, .dark])
    func `a row without a value is quiet text or a block`(scheme: ColorScheme) throws {
        let (rects, pixels) = try drawn(BatteryPreviewContent.states(), scheme)
        let word = try #require(rects["breakdown.time.value"])
        #expect(word.width > 50, "the words, not a block")
        let inked = mostInked(pixels, in: word, background: rgba(.surface1, scheme))
        expectPixel(pixels, column: inked.column, row: inked.row, over(.ink3, .surface1, scheme), "No reading")
        let block = try #require(rects["breakdown.maximumCapacity.value"])
        expectFill(pixels, at: CGPoint(x: block.midX, y: block.midY), over(.surface3, .surface1, scheme), "the block")
    }

    // MARK: The top users' heading

    /// How many pixels of a section differ, past the reference tolerance, from the same rows of a whole drawing that
    /// starts `top` pixels down.
    private func differing(_ section: Pixels, from top: Int, in whole: Pixels) -> Int {
        var count = 0
        for row in 0 ..< section.height {
            for column in 0 ..< section.width {
                let (here, there) = ((row * section.width + column) * 4, ((top + row) * whole.width + column) * 4)
                guard there + 3 < whole.bytes.count else {
                    count += 1
                    continue
                }
                if (0 ..< 4).contains(where: {
                    abs(Int(section.bytes[here + $0]) - Int(whole.bytes[there + $0])) > ReferenceImages.channelTolerance
                }) {
                    count += 1
                }
            }
        }
        return count
    }

    /// The top users are headed "by app · power", and nothing else: the dropdown's list, as drawn, is the shared
    /// section handed the power words. Both are drawn here in the same run, so this holds on every macOS release,
    /// where the reference images are skipped on another one. Swapping memory's words in makes the headings differ.
    @Test(arguments: [ColorScheme.light, .dark])
    func `the top users' detail says power`(scheme: ColorScheme) throws {
        let (rects, whole) = try drawn(BatteryPreviewContent.battery(), scheme)
        let users = try #require(rects["topUsers"])
        let section = { (detail: String) throws -> Pixels in
            let view = TopUsersSection(
                list: BatteryDropdownSamples.battery.topUsers,
                detail: detail,
                whole: nil,
                open: .constant(BatteryDropdownSamples.open)
            )
            return try #require(Pixels(ReferenceImages.render(view, scheme: scheme)))
        }
        let top = Int(users.minY * 2)
        let power = try section(DropdownText.detail(of: .power))
        #expect(power.width == Int(users.width * 2) && power.height == Int(users.height * 2))
        #expect(differing(power, from: top, in: whole) == 0, "the list is the shared section with the power words")
        // The check can fail: the same section with another measure's words differs, in the heading only.
        for words in [DropdownText.detail(of: .memory), DropdownText.detail(of: .cpu), DropdownText.detail(of: .disk)] {
            let other = try section(words)
            #expect(differing(other, from: top, in: whole) > 0, "\"\(words)\" would not be told apart")
        }
        #expect(DropdownText.detail(of: .power) == "by app · power")
    }

    // MARK: Time

    /// Nothing in the view depends on the time, an animation, the pointer or a load that ends later. Drawn by Core
    /// Graphics: on the GPU, two drawings differ when the GPU's warm-up ends between them (`ReferenceImages.Drawing`).
    @Test func `drawing the same view twice gives the same pixels`() throws {
        for content in [AnyView(BatteryPreviewContent.battery()), AnyView(BatteryPreviewContent.states())] {
            let view = content.environment(\.dropdownHeightLimit, .infinity)
            let draw = {
                try ReferenceImages.image(of: GlancePreviewFrame(scheme: .dark) { view }, drawing: .coreGraphics)
            }
            let (first, second) = try (draw(), draw())
            #expect(try !#require(Pixels(first)).isUniform, "nothing was drawn")
            let comparison = Comparison(first, second)
            #expect(comparison.sameSize)
            #expect(comparison.largestDifference == 0)
        }
    }
}
