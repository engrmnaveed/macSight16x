// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The first run's fills and inks sampled against the tokens the frames name, in light and dark and with Increase
/// Contrast (views.md §5.1, §18), at 2×, within 2 of 255 on every channel.
@MainActor
struct FirstRunFillTests {
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]

    private struct Drawn {
        let pixels: Pixels
        let rects: [String: CGRect]
        let scheme: ColorScheme

        func part(_ name: String) throws -> CGRect {
            try #require(rects[name], "\(name) was not drawn")
        }

        func expect(_ point: CGPoint, _ color: [Int], _ what: String) {
            expectFill(pixels, at: point, color, what)
        }

        /// The ink of a part's first line of words, where a stem covers a whole pixel.
        func expectInk(_ name: String, _ ink: ColorToken, on background: ColorToken = .surface1) throws {
            let inked = try mostInked(pixels, in: part(name), background: rgba(background, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(ink, scheme), name)
        }
    }

    private func draw(_ page: FirstRunPage, scheme: ColorScheme, contrast: Bool = false) throws -> Drawn {
        let view = FirstRunPreviewContent.screen(page)
        return try Drawn(
            pixels: WindowCheck.pixels(of: view, scheme: scheme, increasedContrast: contrast),
            rects: WindowCheck.rects(of: view, scheme: scheme, increasedContrast: contrast),
            scheme: scheme
        )
    }

    /// `.onb` is `surface-1`; its footer `surface-0` with a line of `line` on top.
    @Test(arguments: schemes)
    func `the window is surface-1 and its footer surface-0 under a line`(scheme: ColorScheme) throws {
        for kind in FirstRunPage.Kind.allCases {
            let drawn = try draw(FirstRunSamples.page(kind), scheme: scheme)
            drawn.expect(CGPoint(x: 12, y: 200), rgba(.surface1, scheme), "the window")
            drawn.expect(CGPoint(x: 340, y: 420), over(.line, .surface0, scheme), "the footer's line")
            drawn.expect(CGPoint(x: 340, y: 421), rgba(.surface0, scheme), "the footer")
        }
    }

    /// `.steps`: `ink` for the screen shown, `surface-3` for the others, which Increase Contrast makes `line-strong`.
    @Test(arguments: schemes)
    func `one step is lit, the one shown`(scheme: ColorScheme) throws {
        for (contrast, other) in [(false, ColorToken.surface3), (true, .lineStrong)] {
            for (shown, kind) in FirstRunPage.Kind.allCases.enumerated() {
                let drawn = try draw(FirstRunSamples.page(kind), scheme: scheme, contrast: contrast)
                for index in 0 ..< 4 {
                    let dot = try drawn.part("step.\(index + 1)")
                    let color = index == shown ? rgba(.ink, scheme) : over(other, .surface0, scheme)
                    drawn.expect(CGPoint(x: dot.midX, y: dot.midY), color, "step \(index + 1) of screen \(shown + 1)")
                }
            }
        }
    }

    /// Titles in `ink`, all that is under them in `ink-2`.
    @Test(arguments: schemes)
    func `words take the frames' inks`(scheme: ColorScheme) throws {
        for kind in FirstRunPage.Kind.allCases {
            let drawn = try draw(FirstRunSamples.page(kind), scheme: scheme)
            try drawn.expectInk("title", .ink)
            try drawn.expectInk("paragraph.0", .ink2)
        }
        let welcome = try draw(FirstRunSamples.welcome, scheme: scheme)
        try welcome.expectInk("name", .ink)
        try welcome.expectInk("note.0", .ink2)
        try welcome.expectInk("note.1", .ink2)
        let connections = try draw(FirstRunSamples.connections, scheme: scheme)
        try connections.expectInk("list.heading", .ink)
        try connections.expectInk("list.4", .ink2)
        let last = try draw(FirstRunSamples.menuBar(notice: FirstRunSamples.demoMode), scheme: scheme)
        try last.expectInk("meter.row.3", .ink2)
        try last.expectInk("notice", .ink2, on: .surface0)
        let line = FirstRunSamples.menuBar(insteadOfChoices: FirstRunSamples.moveToApplications)
        try draw(line, scheme: scheme).expectInk("insteadOfChoices", .ink)
    }

    /// The design system's mark: rows lit 3, 2, 4 and 1 from the top. At 64 pt a cell has corners of `radius-xs`.
    @Test(arguments: schemes)
    func `the mark has its pattern, and its cells have round corners`(scheme: ColorScheme) throws {
        let drawn = try draw(FirstRunSamples.welcome, scheme: scheme)
        let mark = try drawn.part("mark")
        for (row, lit) in [3, 2, 4, 1].enumerated() {
            for column in 0 ..< 4 {
                let cell = CGPoint(x: mark.minX + 2 + CGFloat(column) * 16, y: mark.minY + 2 + CGFloat(row) * 16)
                let color = column < lit ? rgba(.cellOn, scheme) : over(.cellOff, .surface1, scheme)
                drawn.expect(CGPoint(x: cell.x + 6, y: cell.y + 6), color, "cell \(row), \(column)")
                drawn.expect(CGPoint(x: cell.x, y: cell.y + 6), color, "the side of cell \(row), \(column)")
                drawn.expect(cell, rgba(.surface1, scheme), "the corner of cell \(row), \(column)")
            }
        }
    }

    /// The meter as it is, the sample's 1, 2, 2 and 3.
    @Test(arguments: schemes)
    func `the enlarged meter shows the levels it is given`(scheme: ColorScheme) throws {
        let drawn = try draw(FirstRunSamples.menuBar(), scheme: scheme)
        let meter = try drawn.part("meter")
        for (row, lit) in GlanceSamples.calmMeter.rows.enumerated() {
            for column in 0 ..< 4 {
                let center = CGPoint(x: meter.minX + 8 + CGFloat(column) * 16, y: meter.minY + 8 + CGFloat(row) * 16)
                let color = column < lit ? rgba(.cellOn, scheme) : over(.cellOff, .surface1, scheme)
                drawn.expect(center, color, "cell \(row), \(column)")
            }
        }
    }

    /// The vitals' card has a line around it, `line-strong` with Increase Contrast; a line of the list has the color of
    /// an unlit cell before it, and no status color.
    @Test(arguments: schemes)
    func `the vitals have a line around them, and a line of the list an unlit cell`(scheme: ColorScheme) throws {
        for (contrast, line) in [(false, ColorToken.line), (true, .lineStrong)] {
            let drawn = try draw(FirstRunSamples.vitals, scheme: scheme, contrast: contrast)
            let vitals = try drawn.part("vitals")
            drawn.expect(CGPoint(x: vitals.minX, y: vitals.midY), over(line, .surface1, scheme), "the card's line")
        }
        let drawn = try draw(FirstRunSamples.connections, scheme: scheme)
        let cell = try drawn.part("list.0.cell")
        drawn.expect(CGPoint(x: cell.midX, y: cell.midY), over(.cellOff, .surface1, scheme), "the cell")
    }
}
