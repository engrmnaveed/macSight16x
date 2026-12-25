// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The timeline's fills sampled against the color tokens, in light and dark (views.md §5.1, §13.5): the card on the
/// content area, the hairline between two lines, each kind of mark with its badge, the sentence in `ink`, the time in
/// `ink-3`, and the Unavailable banner. Each is sampled where a rendered rectangle says the part is, at 2×, within 2 of
/// 255 on every channel.
@MainActor
struct ActivityFillTests {
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]

    private func render(
        _ page: ActivityPage = .timeline(ActivitySamples.timeline),
        scheme: ColorScheme,
        contrast: Bool = false
    ) throws -> (pixels: Pixels, rects: [String: CGRect]) {
        let view = ActivityPreviewContent.content(page)
        return try (
            WindowCheck.pixels(of: view, scheme: scheme, increasedContrast: contrast),
            WindowCheck.rects(of: view, scheme: scheme, increasedContrast: contrast)
        )
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    @Test(arguments: schemes)
    func `the card is surface-1 on surface-0, with a hairline between two lines`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme)
        let row = try part(rects, "row.0")
        // Between the mark and the sentence, where nothing is drawn.
        expectFill(pixels, at: CGPoint(x: row.minX + 41, y: row.minY + 3), rgba(.surface1, scheme), "the card's fill")
        expectFill(pixels, at: CGPoint(x: 10, y: 10), rgba(.surface0, scheme), "the content area")
        let line = try part(rects, "row.1.line")
        expectFill(pixels, at: CGPoint(x: line.midX, y: line.minY), over(.line, .surface1, scheme), "the hairline")
        expectFill(
            pixels, at: CGPoint(x: line.midX, y: line.minY + 1), rgba(.surface1, scheme), "the next line's fill"
        )
    }

    /// An agent's tile is `accent-soft` with a `surface-1` badge at its corner; macOS's and an app's are `surface-3`
    /// with a `line` outline and no badge.
    @Test(arguments: schemes)
    func `each kind of mark has its tile`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme)
        let agent = try part(rects, "row.0.mark")
        // Near the tile's top left, inside its corner's curve and clear of the glyph.
        let corner = CGPoint(x: agent.minX + 2.5, y: agent.minY + 2.5)
        expectFill(pixels, at: corner, rgba(.accentSoft, scheme), "an agent's tile")
        // The badge's circle stands 3.2 past the tile's corner: its center is 1.8 inside the tile's corner.
        let badge = CGPoint(x: agent.maxX + 3.2 - 5, y: agent.maxY + 3.2 - 5)
        let beside = CGPoint(x: badge.x + 3.5, y: badge.y)
        expectFill(pixels, at: beside, rgba(.surface1, scheme), "the badge's circle, beside its glyph")
        for (place, what) in [(4, "an app's tile"), (7, "macOS's tile")] {
            let tile = try part(rects, "row.\(place).mark")
            expectFill(pixels, at: CGPoint(x: tile.minX + 2.5, y: tile.minY + 2.5), rgba(.surface3, scheme), what)
            let outline = over(.line, .surface3, scheme)
            expectPixel(pixels, column: Int(tile.minX * 2), row: Int(tile.midY * 2), outline, "\(what)'s outline")
            expectFill(
                pixels, at: CGPoint(x: tile.maxX + 1, y: tile.maxY + 1), rgba(.surface1, scheme), "no badge by \(what)"
            )
        }
    }

    /// With Increase Contrast an agent's tile gains a `line-strong` outline (tokens.json, `increaseContrast.rules`).
    @Test(arguments: schemes)
    func `with Increase Contrast an agent's tile has a line-strong outline`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme, contrast: true)
        let agent = try part(rects, "row.0.mark")
        expectPixel(
            pixels, column: Int(agent.minX * 2), row: Int(agent.midY * 2), over(.lineStrong, .accentSoft, scheme),
            "the agent tile's outline"
        )
        let (plain, _) = try render(scheme: scheme)
        expectPixel(
            plain, column: Int(agent.minX * 2), row: Int(agent.midY * 2), rgba(.accentSoft, scheme),
            "no outline without Increase Contrast"
        )
    }

    /// The text's color, at the pixel farthest from the card's fill, where a stem covers a whole pixel.
    @Test(arguments: schemes)
    func `the sentence is ink and the time ink-3`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme)
        let background = rgba(.surface1, scheme)
        let sentence = try part(rects, "row.1.sentence")
        let inked = mostInked(pixels, in: sentence, background: background)
        expectPixel(pixels, column: inked.column, row: inked.row, rgba(.ink, scheme), "the sentence")
        let time = try part(rects, "row.1.time")
        let timeInked = mostInked(pixels, in: time, background: background)
        expectPixel(pixels, column: timeInked.column, row: timeInked.row, rgba(.ink3, scheme), "the time")
    }

    @Test(arguments: schemes)
    func `the Unavailable banner is surface-2 with its sentence in ink`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(ActivitySamples.unavailable, scheme: scheme)
        let banner = try part(rects, "banner")
        expectFill(pixels, at: CGPoint(x: banner.maxX - 8, y: banner.midY), rgba(.surface2, scheme), "the banner")
        let inked = mostInked(pixels, in: banner.insetBy(dx: 12, dy: 8), background: rgba(.surface2, scheme))
        expectPixel(pixels, column: inked.column, row: inked.row, rgba(.ink, scheme), "the banner's sentence")
    }

    // MARK: The lead word (views.md §13.8)

    nonisolated static let contrasts = [false, true]

    /// The lead's glyph is drawn in its notice's status color: the Stopped octagon in `danger`, the New dot in
    /// `notice`. With Increase Contrast too, since the status colors have no variant of their own (decision #6f) and
    /// weight 600 stands in (`ActivityLineTextTests`).
    @Test(arguments: schemes, contrasts)
    func `a lead's glyph is its notice's color, with or without Increase Contrast`(
        scheme: ColorScheme,
        contrast: Bool
    ) throws {
        let (pixels, rects) = try render(scheme: scheme, contrast: contrast)
        let stopped = try part(rects, "row.2.lead")
        expectFill(pixels, at: CGPoint(x: stopped.midX, y: stopped.midY), rgba(.danger, scheme), "Stopped's octagon")
        let new = try part(rects, "row.5.lead")
        expectFill(pixels, at: CGPoint(x: new.midX, y: new.midY), rgba(.notice, scheme), "New's dot")
    }

    /// Each notice's color, from the one place it is chosen: New `notice`, Held `warn`, Stopped `danger`, in light,
    /// dark and with Increase Contrast.
    @Test(arguments: schemes, contrasts)
    func `each notice's lead color is its status token`(scheme: ColorScheme, contrast: Bool) throws {
        let notices = ActivityLine.Notice.allCases
        let swatches = HStack(spacing: 0) {
            ForEach(Array(notices.enumerated()), id: \.offset) { index, notice in
                Rectangle().fill(ActivityLead.color(notice)).frame(width: 20, height: 20).frameProbe("swatch.\(index)")
            }
        }
        let pixels = try WindowCheck.pixels(of: swatches, scheme: scheme, increasedContrast: contrast)
        let rects = WindowCheck.rects(of: swatches, scheme: scheme, increasedContrast: contrast)
        for (index, token) in [ColorToken.notice, .warn, .danger].enumerated() {
            let swatch = try part(rects, "swatch.\(index)")
            expectFill(pixels, at: CGPoint(x: swatch.midX, y: swatch.midY), rgba(token, scheme), "\(notices[index])")
        }
    }
}
