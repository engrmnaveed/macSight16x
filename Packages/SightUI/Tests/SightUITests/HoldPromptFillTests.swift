// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The hold prompt's fills and inks sampled against the color tokens C1b names, in light and dark and with Increase
/// Contrast (views.md §5.1, §12.13), at 2×, within 2 of 255 on every channel.
@MainActor
struct HoldPromptFillTests {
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

        /// The ink of the words or the glyph in a part, where a stem covers a whole pixel; of its first line where
        /// `lines` says how many it has, or of its last with `last`.
        func expectInk(_ name: String, _ ink: ColorToken, on background: ColorToken, lines: Int = 1, last: Bool = false)
            throws
        {
            let rect = try part(name)
            let line = rect.divided(atDistance: rect.height / CGFloat(lines), from: last ? .maxYEdge : .minYEdge).slice
            let inked = mostInked(pixels, in: line, background: rgba(background, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(ink, scheme), name)
        }

        /// Nothing at all is drawn in a place.
        func expectEmpty(_ place: CGRect, _ background: ColorToken = .surface1) throws {
            let clear = rgba(background, scheme)
            try #require(!place.isEmpty)
            let inked = mostInked(pixels, in: place, background: clear)
            expectPixel(pixels, column: inked.column, row: inked.row, clear, "\(place)")
        }
    }

    private func draw(
        _ prompt: HoldPromptContent = HoldSamples.upload,
        state: HoldPromptState = HoldSamples.state,
        details: Bool = false,
        scheme: ColorScheme,
        contrast: Bool = false
    ) throws -> Drawn {
        let view = HoldPreviewContent.prompt(prompt, state: state, showsDetails: details)
        return try Drawn(
            pixels: WindowCheck.pixels(of: view, scheme: scheme, increasedContrast: contrast),
            rects: WindowCheck.rects(of: view, scheme: scheme, increasedContrast: contrast),
            scheme: scheme
        )
    }

    /// C1b: `bg-warn c-warn` on the strip, `surface-1` on the panel, `bg0` with a hairline on the footer.
    @Test(arguments: schemes)
    func `the strip is warn-soft, the panel surface-1 and the footer surface-0`(scheme: ColorScheme) throws {
        let drawn = try draw(scheme: scheme)
        let strip = try drawn.part("strip"), footer = try drawn.part("footer"), panel = try drawn.part("panel")
        let clear = panel.midX
        drawn.expect(CGPoint(x: clear, y: strip.midY), over(.warnSoft, .surface1, scheme), "the strip")
        drawn.expect(CGPoint(x: clear, y: strip.maxY + 6), rgba(.surface1, scheme), "the panel")
        drawn.expect(CGPoint(x: clear, y: footer.minY), over(.line, .surface0, scheme), "the footer's line")
        drawn.expect(CGPoint(x: 6, y: footer.midY), rgba(.surface0, scheme), "the footer")
        for name in ["strip.glyph", "strip.held", "strip.countdown"] {
            try drawn.expectInk(name, .warn, on: .warnSoft)
        }
    }

    /// The ring stands just inside the panel's edge, stronger with Increase Contrast.
    @Test(arguments: schemes)
    func `the panel has a line around it`(scheme: ColorScheme) throws {
        for (contrast, line) in [(false, ColorToken.line), (true, .lineStrong)] {
            let drawn = try draw(scheme: scheme, contrast: contrast)
            let panel = try drawn.part("panel")
            let middle = try drawn.part("why").midY
            for across in [panel.minX, panel.maxX - 1] {
                drawn.expect(CGPoint(x: across, y: middle), over(line, .surface1, scheme), "the ring")
            }
            drawn.expect(CGPoint(x: panel.minX + 1, y: middle), rgba(.surface1, scheme), "beside the ring")
        }
    }

    /// C1b: names in `ink`, the project and what is known in `ink2`, labels in `ink-3`.
    @Test(arguments: schemes)
    func `the words above the answers are in their inks`(scheme: ColorScheme) throws {
        let drawn = try draw(scheme: scheme)
        for name in ["who.name", "sentence", "place.name"] {
            try drawn.expectInk(name, .ink, on: .surface1)
        }
        for name in ["who.rest", "place.caption", "why.0", "why.1", "why.2"] {
            try drawn.expectInk(name, .ink2, on: .surface1)
        }
        for name in ["place.label", "why.label"] {
            try drawn.expectInk(name, .ink3, on: .surface1)
        }
        try draw(HoldSamples.service, scheme: scheme).expectInk("place.service", .ink, on: .surface1)
        // The words where a place is not known are no fact, so they are quieter than a name.
        try draw(HoldSamples.nowhere, scheme: scheme).expectInk("place.name", .ink2, on: .surface1)
    }

    /// Its place is empty until an answer is held back.
    @Test(arguments: schemes)
    func `the line that an answer is held back is in ink, and nothing is there without it`(scheme: ColorScheme) throws {
        try draw(state: HoldSamples.heldBack, scheme: scheme).expectInk("heldBack", .ink, on: .surface1)
        let without = try draw(scheme: scheme)
        try without.expectEmpty(without.part("room.heldBack").insetBy(dx: 16, dy: 1))
    }

    /// C1b: `.btn.pri` for the answer that allows nothing, `.btn` for the others.
    @Test(arguments: schemes)
    func `the answer that allows nothing is the only filled one`(scheme: ColorScheme) throws {
        let drawn = try draw(scheme: scheme)
        let keep = try drawn.part("choice.keepStopped")
        drawn.expect(CGPoint(x: keep.maxX - 8, y: keep.midY), rgba(.ink, scheme), "Keep stopped")
        for last in [false, true] {
            try drawn.expectInk("choice.keepStopped.words", .surface1, on: .ink, lines: 2, last: last)
        }
        for name in ["choice.allowOnce", "choice.allowForSession"] {
            let box = try drawn.part(name)
            drawn.expect(CGPoint(x: box.maxX - 8, y: box.midY), rgba(.surface1, scheme), name)
            drawn.expect(CGPoint(x: box.midX, y: box.minY), over(.lineStrong, .surface1, scheme), "\(name)'s border")
            try drawn.expectInk("\(name).words", .ink, on: .surface1, lines: 2)
            try drawn.expectInk("\(name).words", .ink2, on: .surface1, lines: 2, last: true)
        }
    }

    /// "Add to scope" makes a rule that lasts, so it is a plain button and never the one that stands out.
    @Test(arguments: schemes)
    func `the answer that adds to the scope is not filled`(scheme: ColorScheme) throws {
        let drawn = try draw(state: HoldSamples.adding, scheme: scheme)
        let box = try drawn.part("step.confirm")
        drawn.expect(CGPoint(x: box.maxX - 4, y: box.midY), rgba(.surface1, scheme), "Add to scope")
        drawn.expect(CGPoint(x: box.midX, y: box.minY), over(.lineStrong, .surface1, scheme), "its border")
        try drawn.expectInk("step.confirm", .ink, on: .surface1)
    }

    /// The accent means an agent or a bot, and nothing else is drawn in it.
    @Test(arguments: schemes)
    func `an agent's chip and a bot's are accent-soft`(scheme: ColorScheme) throws {
        for prompt in [HoldSamples.upload, HoldSamples.service] {
            let drawn = try draw(prompt, scheme: scheme), chip = try drawn.part("who.chip")
            drawn.expect(CGPoint(x: chip.minX + 4, y: chip.midY), over(.accentSoft, .surface1, scheme), "the chip")
        }
    }

    /// Their room is empty: neither an answer that is not offered nor what it could say is drawn, and while the step
    /// for the scope is open neither the answers nor the link to it.
    @Test(arguments: schemes)
    func `what is not offered now draws nothing`(scheme: ColorScheme) throws {
        let gaveUp = try draw(HoldSamples.gaveUp, scheme: scheme)
        try gaveUp.expectEmpty(gaveUp.part("room.allowOnce"), .surface1)
        let adding = try draw(state: HoldSamples.adding, scheme: scheme)
        try adding.expectEmpty(adding.part("footer.scope"), .surface0)
        let answers = try adding.part("answers").insetBy(dx: 16, dy: 0), confirm = try adding.part("step.confirm")
        try adding.expectEmpty(answers.divided(atDistance: confirm.maxY - answers.minY, from: .minYEdge).remainder)
    }

    @Test(arguments: schemes)
    func `the lines under the answers and the footer's controls are in their inks`(scheme: ColorScheme) throws {
        let drawn = try draw(HoldSamples.several, state: HoldSamples.changing, details: true, scheme: scheme)
        try drawn.expectInk("notes.said.0", .ink, on: .surface1)
        for place in 0 ..< 5 {
            try drawn.expectInk("notes.\(place)", .ink2, on: .surface1)
        }
        try drawn.expectInk("footer.scope", .ink2, on: .surface0)
        for name in ["details.reason", "details.ports"] where drawn.rects[name] != nil {
            try drawn.expectInk(name, .ink2, on: .surface1)
        }
        try drawn.expectInk("details.decision.label", .ink3, on: .surface1)
        let details = try drawn.part("details")
        drawn.expect(CGPoint(x: details.midX, y: details.minY), over(.line, .surface1, scheme), "the details' line")
        try draw(state: HoldSamples.adding, scheme: scheme).expectInk("step.sentence", .ink, on: .surface1)
    }
}
