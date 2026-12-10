// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The color of the text of the CPU detail, of the table's bars, and of its states, sampled against the color tokens in
/// light and dark (docs/engineering/views.md §5.1), where a rendered rectangle says each part is, at 2×, within 2 of
/// 255 on every channel. The cards, the cores and the chart are `CPUDetailFillTests`'.
@MainActor
struct CPUDetailInkTests {
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]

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

    // MARK: Text

    /// The pixel farthest from the background in a rectangle is the text's own color: at 2× each glyph has a stem that
    /// covers whole pixels.
    private func expectInk(
        _ pixels: Pixels,
        _ rect: CGRect,
        _ token: ColorToken,
        _ what: String,
        _ scheme: ColorScheme,
        background: ColorToken = .surface1
    ) {
        let ink = mostInked(pixels, in: rect, background: rgba(background, scheme))
        expectPixel(pixels, column: ink.column, row: ink.row, rgba(token, scheme), "\(what) is \(token.name)")
    }

    private func expectInk(
        _ pixels: Pixels,
        _ rects: [String: CGRect],
        _ name: String,
        _ token: ColorToken,
        _ scheme: ColorScheme,
        background: ColorToken = .surface1
    ) throws {
        try expectInk(pixels, part(rects, name), token, name, scheme, background: background)
    }

    @Test(arguments: schemes)
    func `the big number is ink, its second line ink-2, the labels ink-3 and the values ink`(
        scheme: ColorScheme
    ) throws {
        let (pixels, rects) = try render(scheme: scheme)
        try expectInk(pixels, rects, "now.value", .ink, scheme, background: .surface0)
        try expectInk(pixels, rects, "now.cores", .ink2, scheme, background: .surface0)
        for name in ["now.user", "now.system", "now.load", "now.uptime"] {
            try expectInk(pixels, rects, name, .ink, scheme, background: .surface0)
        }
        // A row's label, in the 96 column before its value.
        let rows = try part(rects, "now.rows")
        expectInk(
            pixels,
            CGRect(x: rows.minX, y: rows.minY, width: 96, height: 18),
            .ink3,
            "a row's label",
            scheme,
            background: .surface0
        )
    }

    @Test(arguments: schemes)
    func `the history's title, peak and labels are ink-3 and a key's label ink-2`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme)
        for name in ["history.title", "history.peak", "history.values", "history.times"] {
            try expectInk(pixels, rects, name, .ink3, scheme)
        }
        try expectInk(pixels, rects, "cores.number.0", .ink3, scheme)
        let key = try part(rects, "history.key.0")
        // After the 14 pt line and its 4 pt gap.
        expectInk(
            pixels,
            CGRect(x: key.minX + 18, y: key.minY, width: key.width - 18, height: key.height),
            .ink2,
            "a key's label",
            scheme
        )
        // A key's line is the line's color.
        expectFill(
            pixels,
            at: CGPoint(x: key.minX + 6, y: key.midY),
            mix(.viz1, .surface1, coverage: 1, scheme),
            "the user key's line"
        )
    }

    @Test(arguments: schemes)
    func `the sentences under the chart are ink-3 and the empty state's sentence is ink`(
        scheme: ColorScheme
    ) throws {
        let week = try render(CPUDetailSamples.detail(.last7Days), scheme: scheme)
        try expectInk(week.pixels, week.rects, "history.breakExplanation", .ink3, scheme)
        let empty = try render(CPUDetailSamples.collecting, scheme: scheme)
        try expectInk(empty.pixels, empty.rects, "history.collecting", .ink, scheme)
        try expectInk(empty.pixels, empty.rects, "history.caption", .ink3, scheme)
    }

    // MARK: The table

    /// A bar is `ink-3` for the share of the CPU in use on `surface-3`: 9% of 23% is 39% of the 160; 1% is 4%.
    @Test(arguments: schemes)
    func `a bar is ink-3 for its share on surface-3`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(depth: .detail, scheme: scheme)
        let first = try part(rects, "table.row.0.bar")
        expectFill(pixels, at: CGPoint(x: first.minX + 5, y: first.midY), rgba(.ink3, scheme), "the first row's fill")
        expectFill(
            pixels,
            at: CGPoint(x: first.minX + 0.39 * first.width + 4, y: first.midY),
            rgba(.surface3, scheme),
            "past its share"
        )
        expectFill(pixels, at: CGPoint(x: first.maxX - 5, y: first.midY), rgba(.surface3, scheme), "…to the end")
        let last = try part(rects, "table.row.4.bar")
        expectFill(pixels, at: CGPoint(x: last.minX + 3, y: last.midY), rgba(.ink3, scheme), "the last row's fill")
        expectFill(pixels, at: CGPoint(x: last.minX + 20, y: last.midY), rgba(.surface3, scheme), "…and its well")
    }

    // MARK: States

    @Test(arguments: schemes)
    func `a skeleton is surface-3`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(CPUDetailSamples.loading, depth: .detail, scheme: scheme)
        for name in ["now.value", "cores.area", "history.chart"] {
            let block = try part(rects, name)
            expectFill(pixels, at: CGPoint(x: block.midX, y: block.midY), rgba(.surface3, scheme), "\(name)'s block")
        }
    }

    /// Where the source cannot be read, the chart and the cores have a dashed outline in `line-strong` with the cause.
    @Test(arguments: schemes)
    func `an unavailable source leaves a dashed note where the chart and the cores would be`(
        scheme: ColorScheme
    ) throws {
        let (pixels, rects) = try render(CPUDetailSamples.unavailable, depth: .detail, scheme: scheme)
        for name in ["history.chart", "cores.area"] {
            let note = try part(rects, name)
            expectFill(
                pixels,
                at: CGPoint(x: note.midX, y: note.maxY - 4),
                rgba(.surface1, scheme),
                "inside \(name)'s note"
            )
            let row = Int(note.minY * 2)
            let outline = over(.lineStrong, .surface1, scheme)
            let columns = (Int(note.minX * 2) + 40) ..< (Int(note.maxX * 2) - 40)
            #expect(
                columns.contains { column in
                    zip(pixels[column, row] ?? [], outline).allSatisfy { abs($0 - $1) <= 2 }
                },
                "\(name)'s note has a line-strong outline"
            )
        }
    }
}
