// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The update window's fills and inks sampled against the tokens docs/engineering/views.md §19.5 names, in light and
/// dark and with Increase Contrast, at 2×, within 2 of 255 on every channel.
@MainActor
struct UpdateWindowFillTests {
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]

    private struct Drawn {
        let pixels: Pixels
        let rects: [String: CGRect]
        let scheme: ColorScheme

        func expect(_ point: CGPoint, _ color: [Int], _ what: String) {
            expectFill(pixels, at: point, color, what)
        }

        /// The ink of a part's words, where a stem covers a whole pixel.
        func expectInk(_ name: String, _ ink: ColorToken, on background: ColorToken = .surface1) throws {
            let part = try #require(rects[name], "\(name) was not drawn")
            let inked = mostInked(pixels, in: part, background: rgba(background, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(ink, scheme), name)
        }
    }

    private func draw(
        _ page: UpdateSamples.Page, scheme: ColorScheme, contrast: Bool = false, drawing: ReferenceImages.Drawing = .gpu
    ) throws -> Drawn {
        let view = UpdatePreviewContent.window(page)
        return try Drawn(
            pixels: WindowCheck.pixels(of: view, scheme: scheme, increasedContrast: contrast, drawing: drawing),
            rects: WindowCheck.rects(of: view, scheme: scheme, increasedContrast: contrast),
            scheme: scheme
        )
    }

    /// Solid surfaces under all of it: no glass, and no color of a status, whatever it says.
    @Test(arguments: schemes)
    func `the window is surface-1 and its footer surface-0 under a line`(scheme: ColorScheme) throws {
        for (name, page) in UpdateSamples.all where name != "offered" {
            let drawn = try draw(page, scheme: scheme)
            drawn.expect(CGPoint(x: 8, y: 50), rgba(.surface1, scheme), "\(name), the window")
            drawn.expect(CGPoint(x: 8, y: 102), over(.line, .surface0, scheme), "\(name), the footer's line")
            drawn.expect(CGPoint(x: 8, y: 103), rgba(.surface0, scheme), "\(name), the footer")
        }
    }

    @Test(arguments: schemes)
    func `words take their inks`(scheme: ColorScheme) throws {
        let offer = try draw(UpdateSamples.offered, scheme: scheme)
        try offer.expectInk("headline", .ink)
        try offer.expectInk("detail", .ink2)
        try offer.expectInk("notes.heading", .ink3)
        try offer.expectInk("note.0", .ink, on: .surface0)
        try offer.expectInk("explanation", .ink2)
        try draw(UpdateSamples.listNotSigned, scheme: scheme).expectInk("headline", .ink)
    }

    /// The meter's two inks, never the accent: it means an agent, a bot or what is selected.
    @Test(arguments: schemes)
    func `the bar is drawn in the meter's inks`(scheme: ColorScheme) throws {
        let drawn = try draw(UpdateSamples.downloading, scheme: scheme)
        let bar = try #require(drawn.rects["bar"])
        drawn.expect(CGPoint(x: bar.minX + 50, y: bar.midY), rgba(.cellOn, scheme), "what is here")
        drawn.expect(CGPoint(x: bar.minX + 200, y: bar.midY), over(.cellOff, .surface1, scheme), "what is not")
    }

    @Test(arguments: schemes)
    func `the notes stand on a card with a line around it`(scheme: ColorScheme) throws {
        for (contrast, line) in [(false, ColorToken.line), (true, .lineStrong)] {
            let drawn = try draw(UpdateSamples.offered, scheme: scheme, contrast: contrast)
            let card = try #require(drawn.rects["notes.card"])
            drawn.expect(CGPoint(x: card.minX, y: card.midY), over(line, .surface0, scheme), "the card's line")
            drawn.expect(CGPoint(x: card.minX + 4, y: card.midY), rgba(.surface0, scheme), "the card")
        }
    }

    /// A mark that is put on one letter again and again is drawn far above the line or under it, and the line is no
    /// higher for it. The notes came over the network, so nothing of them may reach the words that are Sight's own.
    ///
    /// Core Graphics draws both (`ReferenceImages.Drawing.coreGraphics`), since they are compared byte for byte.
    @Test(arguments: ["\u{0310}", "\u{0316}"], schemes)
    func `nothing of a note is drawn outside its card`(mark: String, scheme: ColorScheme) throws {
        func offer(_ marks: Int) -> UpdateSamples.Page {
            UpdateSamples.Page(
                headline: UpdateSamples.offered.headline, detail: UpdateSamples.offered.detail,
                notes: UpdateSamples.notes(["a" + String(repeating: mark, count: marks)]),
                explanation: UpdateSamples.offered.explanation, buttons: UpdateSamples.offered.buttons
            )
        }
        let plain = try draw(offer(0), scheme: scheme, drawing: .coreGraphics)
        let marked = try draw(offer(60), scheme: scheme, drawing: .coreGraphics)
        let card = try #require(marked.rects["notes.card"])
        #expect(plain.rects["notes.card"] == card)
        #expect(marked.pixels.width == plain.pixels.width && marked.pixels.height == plain.pixels.height)

        let scale = ReferenceImages.scale
        let rows = Int(card.minY * scale) ..< Int(card.maxY * scale)
        let changed = (0 ..< plain.pixels.height).filter {
            !marked.pixels.hasSameBytes(as: plain.pixels, inRow: $0)
        }
        #expect(!changed.isEmpty, "no mark was drawn")
        let outside = changed.filter { !rows.contains($0) }
        #expect(outside.isEmpty, "marks are drawn in \(outside.count) rows over or under the card")
        for columns in [0 ..< Int(card.minX * scale), Int(card.maxX * scale) ..< plain.pixels.width] {
            #expect(changed.allSatisfy { marked.pixels.run($0, columns) == plain.pixels.run($0, columns) })
        }
    }

    /// Nothing flashes half a second after an offer comes. Core Graphics draws these two as well.
    @Test(arguments: schemes)
    func `a button that waits for its Return looks the same`(scheme: ColorScheme) throws {
        let (offer, buttons) = (UpdateSamples.offered, UpdateSamples.offered.buttons)
        let armed = try draw(offer, scheme: scheme, drawing: .coreGraphics)
        let waiting = try draw(UpdateSamples.Page(
            headline: offer.headline, detail: offer.detail, notes: offer.notes, explanation: offer.explanation,
            buttons: UpdateSamples.Page.Buttons(main: buttons.main, isMainArmed: false, closing: buttons.closing)
        ), scheme: scheme, drawing: .coreGraphics)
        #expect(armed.rects == waiting.rects)
        #expect((0 ..< armed.pixels.height).allSatisfy {
            armed.pixels.hasSameBytes(as: waiting.pixels, inRow: $0)
        })
    }

    /// One button is filled, the one that goes on.
    @Test(arguments: schemes)
    func `the main button is filled with ink and the others are not`(scheme: ColorScheme) throws {
        let drawn = try draw(UpdateSamples.notInstalled, scheme: scheme)
        for (name, fill) in [("main", ColorToken.ink), ("closing", .surface1), ("other", .surface1)] {
            let button = try #require(drawn.rects[name])
            drawn.expect(CGPoint(x: button.minX + 6, y: button.midY), rgba(fill, scheme), name)
        }
    }
}
