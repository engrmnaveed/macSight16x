// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The connections list's and the inspector's fills sampled against the color tokens, in light and dark and with
/// Increase Contrast (views.md §5.1, §15.8), at 2×, within 2 of 255 on every channel.
@MainActor
struct ConnectionsFillTests {
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]

    private struct Drawn {
        let pixels: Pixels
        let rects: [String: CGRect]
        let scheme: ColorScheme

        func part(_ name: String) throws -> CGRect {
            try #require(rects[name], "\(name) was not drawn")
        }

        /// The ink of the words or the glyph named `name`, where a stem covers a whole pixel.
        func expectInk(_ name: String, _ ink: ColorToken, on background: ColorToken) throws {
            let inked = try mostInked(pixels, in: part(name), background: rgba(background, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(ink, scheme), name)
        }
    }

    private func draw(
        _ connection: InspectedConnection? = ConnectionSamples.hold,
        list: ConnectionList? = nil,
        openHelp: InspectedFact.Kind? = nil,
        scheme: ColorScheme,
        contrast: Bool = false
    ) throws -> Drawn {
        let view = ConnectionPreviewContent.content(connection, list: list, openHelp: openHelp)
        return try Drawn(
            pixels: WindowCheck.pixels(of: view, scheme: scheme, increasedContrast: contrast),
            rects: WindowCheck.rects(of: view, scheme: scheme, increasedContrast: contrast),
            scheme: scheme
        )
    }

    @Test(arguments: schemes)
    func `the list is a card on the window and the pane is surface-1 under a hairline`(scheme: ColorScheme) throws {
        let drawn = try draw(scheme: scheme)
        let card = try drawn.part("list.card"), pane = try drawn.part("pane")
        let header = try drawn.part("header"), row = try drawn.part("row.1")
        let clear = card.maxX - 26
        func expect(_ across: CGFloat, _ down: CGFloat, _ color: [Int], _ what: String) {
            expectFill(drawn.pixels, at: CGPoint(x: across, y: down), color, what)
        }
        expect(card.minX - 10, row.midY, rgba(.surface0, scheme), "beside the card")
        expect(clear, header.midY, rgba(.surface2, scheme), "the header")
        expect(clear, row.midY, rgba(.surface1, scheme), "a row")
        expect(clear, row.minY, over(.line, .surface1, scheme), "a row's hairline")
        expect(clear, row.minY - 14, rgba(.accentSoft, scheme), "the selected row")
        expect(pane.maxX - 10, pane.maxY - 10, rgba(.surface1, scheme), "the pane")
        expect(pane.minX, pane.maxY - 10, over(.line, .surface1, scheme), "the pane's edge")
    }

    @Test(arguments: schemes)
    func `the list's words are in their inks`(scheme: ColorScheme) throws {
        let drawn = try draw(scheme: scheme)
        try drawn.expectInk("list.heading", .ink3, on: .surface0)
        try drawn.expectInk("list.caption", .ink3, on: .surface0)
        try drawn.expectInk("header.time", .ink3, on: .surface2)
        try drawn.expectInk("row.1.time", .ink, on: .surface1)
        try drawn.expectInk("row.1.host", .ink, on: .surface1)
        try drawn.expectInk("row.0.host", .ink, on: .accentSoft)
        try drawn.expectInk("row.0.glyph", .danger, on: .accentSoft)
        try drawn.expectInk("row.1.glyph", .ink3, on: .surface1)
        try drawn.expectInk("row.4.glyph", .notice, on: .surface1)
        // A pass on the selected row's fill is in `ink-2`, which stays apart from it.
        let known = try draw(ConnectionSamples.known, scheme: scheme)
        try known.expectInk("row.3.glyph", .ink2, on: .accentSoft)
    }

    /// Each verdict on the diagram is a glyph and a word in one color, over a line that is broken where nothing goes
    /// through and whole where something does.
    @Test(arguments: schemes)
    func `the verdict is a glyph and a word in its color over its line`(scheme: ColorScheme) throws {
        for (connection, ink, isBroken) in [
            (ConnectionSamples.hold, ColorToken.danger, true), (ConnectionSamples.waiting, .warn, true),
            (ConnectionSamples.known, .ink3, false), (ConnectionSamples.nameHidden, .notice, false),
            (ConnectionSamples.notKnown, .warn, false),
        ] {
            let drawn = try draw(connection, scheme: scheme)
            try drawn.expectInk("path.verdict.glyph", ink, on: .surface1)
            try drawn.expectInk("path.verdict.word", ink, on: .surface1)
            let verdict = try drawn.part("path.verdict")
            let background = rgba(.surface1, scheme)
            let gaps = (Int(verdict.minX * 2) + 1 ..< Int(verdict.maxX * 2) - 1).count { column in
                zip(drawn.pixels[column, Int(verdict.midY * 2)] ?? [], background).allSatisfy { abs($0 - $1) <= 2 }
            }
            #expect((gaps > 10) == isBroken, "\(connection.path.verdict) has \(gaps) clear pixels in its line")
            #expect(isBroken || gaps == 0, "\(connection.path.verdict)")
        }
        // The line before the verdict is plain: no color but the verdict's own part.
        let drawn = try draw(scheme: scheme)
        let host = try drawn.part("path.host"), process = try drawn.part("path.process")
        let point = CGPoint(x: (process.maxX + host.minX) / 2, y: host.midY)
        expectFill(drawn.pixels, at: point, over(.lineStrong, .surface1, scheme), "a plain line")
    }

    @Test(arguments: schemes)
    func `the path's nodes are surface-2 and their words in their inks`(scheme: ColorScheme) throws {
        let drawn = try draw(scheme: scheme)
        for name in ["path.actor", "path.process", "path.host", "path.address"] {
            let node = try drawn.part(name)
            expectFill(drawn.pixels, at: CGPoint(x: node.minX + 4, y: node.midY), rgba(.surface2, scheme), name)
            try drawn.expectInk("\(name).title", .ink, on: .surface2)
            try drawn.expectInk("\(name).caption", .ink3, on: .surface2)
        }
        let mark = try drawn.part("path.mark")
        let tile = CGPoint(x: mark.minX + 2.5, y: mark.midY)
        expectFill(drawn.pixels, at: tile, rgba(.accentSoft, scheme), "an agent's tile")
        let unknown = try draw(ConnectionSamples.notKnown, scheme: scheme)
        try unknown.expectInk("path.host.title", .ink2, on: .surface2)
    }

    /// A label is `ink-3`, a value `ink`, the words that stand where a fact is missing `ink-2`, a note `ink-3`.
    @Test(arguments: schemes)
    func `the facts' words are in their inks`(scheme: ColorScheme) throws {
        let drawn = try draw(scheme: scheme)
        try drawn.expectInk("summary", .ink, on: .surface1)
        try drawn.expectInk("fact.pid.label", .ink3, on: .surface1)
        try drawn.expectInk("fact.pid.line.0", .ink, on: .surface1)
        try drawn.expectInk("fact.owner.line.0", .ink2, on: .surface1)
        try drawn.expectInk("fact.sent.note.0", .ink3, on: .surface1)
        try drawn.expectInk("fact.category.glyph", .ink2, on: .surface1)
        try drawn.expectInk("fact.pid.question.circle", .ink3, on: .surface1)
        try drawn.expectInk("closing", .ink2, on: .surface1)
        let chip = try drawn.part("fact.actor.chip")
        let edge = CGPoint(x: chip.minX + 4, y: chip.midY)
        expectFill(drawn.pixels, at: edge, rgba(.accentSoft, scheme), "Agent's chip")
        let project = try drawn.part("list.chip.1")
        let side = CGPoint(x: project.minX + 4, y: project.midY)
        expectFill(drawn.pixels, at: side, rgba(.surface2, scheme), "the project's chip")
    }

    /// An open "?" is on `accent-soft` in an `accent` ring, the mark in `ink`, and its answer on `surface-2`; a closed
    /// one has no fill.
    @Test(arguments: schemes)
    func `an open question mark has its ring and its answer a box`(scheme: ColorScheme) throws {
        let open = try draw(openHelp: .pid, scheme: scheme), closed = try draw(scheme: scheme)
        let circle = try open.part("fact.pid.question.circle")
        let ring = CGPoint(x: circle.minX + 0.5, y: circle.midY), inside = CGPoint(x: circle.minX + 2, y: circle.midY)
        expectFill(open.pixels, at: ring, rgba(.accent, scheme), "the ring")
        expectFill(open.pixels, at: inside, rgba(.accentSoft, scheme), "the circle")
        try open.expectInk("fact.pid.question.circle", .ink, on: .accentSoft)
        for point in [ring, inside] {
            expectFill(closed.pixels, at: point, rgba(.surface1, scheme), "a closed question mark")
        }
        let answer = try open.part("fact.pid.answer")
        let corner = CGPoint(x: answer.maxX - 4, y: answer.midY)
        expectFill(open.pixels, at: corner, rgba(.surface2, scheme), "the answer's box")
        try open.expectInk("fact.pid.answer", .ink, on: .surface2)
    }

    /// With Increase Contrast the card's outline is `line-strong` and the chips gain an outline, as `.sight.ic` has.
    @Test(arguments: schemes)
    func `with Increase Contrast the card and the chips have their outlines`(scheme: ColorScheme) throws {
        let strong = try draw(scheme: scheme, contrast: true), plain = try draw(scheme: scheme)
        let card = try strong.part("list.card"), row = try strong.part("row.1")
        let edge = CGPoint(x: card.minX, y: row.midY)
        expectFill(strong.pixels, at: edge, over(.lineStrong, .surface1, scheme), "the card's outline")
        expectFill(plain.pixels, at: edge, over(.line, .surface1, scheme), "the plain outline")
        for (name, fill) in [("fact.actor.chip", ColorToken.accentSoft), ("list.chip.1", .surface2)] {
            let chip = try strong.part(name)
            let side = CGPoint(x: chip.minX, y: chip.midY)
            expectFill(strong.pixels, at: side, over(.line, fill, scheme), "\(name)'s outline")
            expectFill(plain.pixels, at: side, rgba(fill, scheme), "\(name) without one")
        }
    }
}
