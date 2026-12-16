// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The 4× table's fills sampled against the color tokens, in light and dark (views.md §5.1, §13.10): the header on
/// `surface-2`, the rows on `surface-1` with a `line` hairline above each, the time in `ink-2`, the words in `ink`, the
/// host and what is not known in `ink-3`, and each verdict's chip in its tone, with a `line` outline under Increase
/// Contrast. Each is sampled where a rendered rectangle says the part is, at 2×, within 2 of 255 on every channel.
@MainActor
struct ActivityTableFillTests {
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]

    private func render(
        _ timeline: ActivityTimeline = ActivityTableSamples.timeline,
        scheme: ColorScheme,
        contrast: Bool = false
    ) throws -> (pixels: Pixels, rects: [String: CGRect]) {
        let view = ActivityPreviewContent.content(.timeline(timeline), depth: .detail)
        return try (
            WindowCheck.pixels(of: view, scheme: scheme, increasedContrast: contrast),
            WindowCheck.rects(of: view, scheme: scheme, increasedContrast: contrast)
        )
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    /// The place of the first sample row with a verdict.
    private func place(of verdict: ActivityTableRow.Verdict, _: [String: CGRect]) throws -> Int {
        let rows = ActivityTableSamples.timeline.tableEntries(.all, sort: .newestFirst)
        return try #require(rows.firstIndex { $0.row?.verdict == verdict }, "\(verdict)")
    }

    @Test(arguments: schemes)
    func `the header is surface-2 and the rows surface-1, a hairline above each row`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme)
        let header = try part(rects, "header")
        let what = try part(rects, "header.what")
        // Past the end of "What happened", where nothing is drawn.
        expectFill(pixels, at: CGPoint(x: what.maxX + 30, y: header.midY), rgba(.surface2, scheme), "the header")
        let row = try part(rects, "row.0")
        let destination = try part(rects, "row.0.destination")
        expectFill(
            pixels, at: CGPoint(x: destination.maxX + 4, y: row.minY + 3), rgba(.surface1, scheme), "a row's fill"
        )
        let line = try part(rects, "row.1.line")
        expectFill(pixels, at: CGPoint(x: line.midX, y: line.minY), over(.line, .surface1, scheme), "the hairline")
    }

    /// The text's color, at the pixel farthest from the row's fill, where a stem covers a whole pixel.
    @Test(arguments: schemes)
    func `each cell's words are in their ink`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme)
        let background = rgba(.surface1, scheme)
        let anthropic = 0
        for (name, token) in [
            ("row.\(anthropic).time", ColorToken.ink2), ("row.\(anthropic).who", .ink), ("row.\(anthropic).what", .ink),
            ("row.\(anthropic).destination", .ink), ("row.\(anthropic).host", .ink3),
            ("row.\(anthropic).sent", .ink3), ("row.1.received", .ink),
        ] {
            let inked = try mostInked(pixels, in: part(rects, name), background: background)
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(token, scheme), name)
        }
        let header = try part(rects, "header.actor")
        let title = mostInked(pixels, in: header, background: rgba(.surface2, scheme))
        expectPixel(pixels, column: title.column, row: title.row, rgba(.ink3, scheme), "a column's title")
    }

    /// Each verdict's chip is filled with its tone and its word drawn in it: a pass neutral, New in `notice`, Stopped
    /// by you in `danger`, each on its soft color (B4: `.chip`, `.chip.notice`, `.chip.danger`).
    @Test(arguments: schemes)
    func `each verdict's chip is in its tone`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme)
        for (verdict, fill, ink) in [
            (ActivityTableRow.Verdict.inScope, ColorToken.surface2, ColorToken.ink2),
            (.new, .noticeSoft, .notice),
            (.stoppedByYou, .dangerSoft, .danger),
        ] {
            let place = try place(of: verdict, rects)
            let chip = try part(rects, "row.\(place).verdict")
            expectRect(rects, "row.\(place).verdict", height: 20)
            // Inside the chip's left padding, clear of the glyph and the corner's curve.
            expectFill(pixels, at: CGPoint(x: chip.minX + 4, y: chip.midY), rgba(fill, scheme), "\(verdict)'s fill")
            let inked = mostInked(pixels, in: chip.insetBy(dx: 8, dy: 3), background: rgba(fill, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(ink, scheme), "\(verdict)'s word")
        }
    }

    /// Every verdict's tone, from the one place it is chosen.
    @Test func `each verdict has its tone and glyph`() {
        let tones = Dictionary(
            uniqueKeysWithValues: ActivityTableRow.Verdict.allCases.map { ($0, ActivityVerdictTone($0)) }
        )
        for verdict in [ActivityTableRow.Verdict.inScope, .allowed] {
            #expect(tones[verdict]?.symbol == "checkmark" && tones[verdict]?.ink == SightColor.ink2)
        }
        #expect(tones[.notDecided]?.symbol == nil && tones[.notDecided]?.fill == SightColor.surface2)
        for (verdicts, notice) in [
            ([ActivityTableRow.Verdict.new, .noted], ActivityLine.Notice.new),
            ([.held, .heldAnswerNotKnown], .held),
            ([.stopped, .stoppedByYou], .stopped),
        ] {
            for verdict in verdicts {
                #expect(tones[verdict]?.symbol == ActivityLead.symbol(notice), "\(verdict)")
                #expect(tones[verdict]?.ink == ActivityLead.color(notice), "\(verdict)")
            }
        }
    }

    /// With Increase Contrast a chip gains a `line` outline (`.sight.ic .chip`); without it, none.
    @Test(arguments: schemes)
    func `with Increase Contrast a chip has a line outline`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme, contrast: true)
        let chip = try part(rects, "row.0.verdict")
        let outline = over(.line, .surface2, scheme)
        expectPixel(pixels, column: Int(chip.minX * 2), row: Int(chip.midY * 2), outline, "the chip's outline")
        let (plain, _) = try render(scheme: scheme)
        expectPixel(plain, column: Int(chip.minX * 2), row: Int(chip.midY * 2), rgba(.surface2, scheme), "none")
    }
}
