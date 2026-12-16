// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The crowded form's rows and the lines under a list, sampled against the color tokens in light and dark (the lead's
/// rulings G1, G3 and G10 on the review): a possible agent's compact row has the neutral tile and its chip and never
/// the accent, an agent's has the accent; the notice and the line that nothing matches are in `ink-2`.
@MainActor
struct AgentsCompactFillTests {
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]

    private func render(
        _ page: AgentsPage,
        scheme: ColorScheme
    ) throws -> (pixels: Pixels, rects: [String: CGRect]) {
        let view = AgentsPreviewContent.content(page)
        return try (WindowCheck.pixels(of: view, scheme: scheme), WindowCheck.rects(of: view, scheme: scheme))
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    @Test(arguments: schemes)
    func `a possible agent's compact row has the neutral tile and its chip, and never the accent`(
        scheme: ColorScheme
    ) throws {
        let rows = [AgentsSamples.aider, AgentsSamples.claudeCode]
        let group = AgentsCrowd.Group(title: "Agents", count: "2", rows: rows)
        let (pixels, rects) = try render(.crowd(AgentsCrowd(count: "2 of 2", groups: [group])), scheme: scheme)
        let possible = try part(rects, "crow.0")
        let tile = try part(rects, "crow.0.tile")
        expectFill(pixels, at: CGPoint(x: tile.minX + 2.5, y: tile.minY + 2.5), rgba(.surface3, scheme), "neutral tile")
        let chip = try part(rects, "crow.0.chip")
        expectFill(pixels, at: CGPoint(x: chip.maxX - 3, y: chip.midY), rgba(.noticeSoft, scheme), "the chip's fill")
        let inked = mostInked(pixels, in: chip.insetBy(dx: 8, dy: 4), background: rgba(.noticeSoft, scheme))
        expectPixel(pixels, column: inked.column, row: inked.row, rgba(.notice, scheme), "the chip's word")
        #expect(!AgentsFillTests.contains(pixels, in: possible, rgba(.accent, scheme), tolerance: 6), "no accent")
        #expect(!AgentsFillTests.contains(pixels, in: possible, rgba(.accentSoft, scheme), tolerance: 2))
        let agent = try part(rects, "crow.1")
        #expect(AgentsFillTests.contains(pixels, in: agent, rgba(.accent, scheme), tolerance: 6), "an agent's badge")
        let agentTile = try part(rects, "crow.1.tile")
        let corner = CGPoint(x: agentTile.minX + 2.5, y: agentTile.minY + 2.5)
        expectFill(pixels, at: corner, rgba(.accentSoft, scheme), "an agent's tile")
    }

    @Test(arguments: schemes)
    func `the notice and the line that nothing matches are ink-2`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(.list(AgentsSamples.listWithNotice), scheme: scheme)
        let notice = try part(rects, "notice")
        let words = CGRect(x: notice.minX + 16, y: notice.minY, width: notice.width - 16, height: notice.height)
        let inked = mostInked(pixels, in: words, background: rgba(.surface0, scheme))
        expectPixel(pixels, column: inked.column, row: inked.row, rgba(.ink2, scheme), "the notice's words")
        let none = try render(.crowd(AgentsSamples.crowdNoMatch), scheme: scheme)
        let line = try part(none.rects, "noMatch")
        let lineInk = mostInked(none.pixels, in: line, background: rgba(.surface0, scheme))
        expectPixel(none.pixels, column: lineInk.column, row: lineInk.row, rgba(.ink2, scheme), "no match")
        for token in [ColorToken.notice, .warn, .danger, .ok] {
            #expect(!AgentsFillTests.contains(pixels, in: notice, rgba(token, scheme)), "a notice is no status color")
        }
    }
}
