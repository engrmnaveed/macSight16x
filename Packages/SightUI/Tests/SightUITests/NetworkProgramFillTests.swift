// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The fills and inks of the card by program against the color tokens, in light and dark (views.md §15.9), sampled as
/// `NetworkFillTests` samples B9's.
@MainActor
struct NetworkProgramFillTests {
    /// One part of the card and the ink its words are in.
    private struct Words {
        let what: String
        let part: String
        let ink: ColorToken
    }

    private func render(_ scheme: ColorScheme) throws -> (pixels: Pixels, rects: [String: CGRect]) {
        let view = NetworkPreviewContent.programs(
            NetworkSamples.programs, width: 924, open: [NetworkSamples.programs.rows[1]]
        )
        return try (WindowCheck.pixels(of: view, scheme: scheme), WindowCheck.rects(of: view, scheme: scheme))
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    @Test(arguments: NetworkFillTests.schemes)
    func `the header is surface-2, every row surface-1, a hairline between`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme)
        let header = try part(rects, "header")
        expectFill(pixels, at: CGPoint(x: 910, y: header.midY), rgba(.surface2, scheme), "the header")
        // The second row is open: what it opened is on the row's own surface.
        for name in ["program.0", "program.1", "program.9", "thisMac"] {
            let row = try part(rects, name)
            expectFill(pixels, at: CGPoint(x: 6, y: row.midY), rgba(.surface1, scheme), name)
        }
        for name in ["program.1.line", "program.9.line", "thisMac.line"] {
            let line = try part(rects, name)
            expectFill(pixels, at: CGPoint(x: line.midX, y: line.minY), over(.line, .surface1, scheme), name)
        }
    }

    @Test(arguments: NetworkFillTests.schemes)
    func `each cell's words are in their ink`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme)
        let words = [
            Words(what: "a program's name", part: "program.0.name", ink: .ink),
            Words(what: "its count", part: "program.0.title", ink: .ink),
            Words(what: "an address", part: "program.0.address.0", ink: .ink2),
            Words(what: "an address it opened", part: "program.1.address.5", ink: .ink2),
            Words(what: "how many more", part: "program.0.more", ink: .ink3),
            Words(what: "what is not kept", part: "program.9.note.0", ink: .ink2),
            Words(what: "last seen", part: "program.0.lastSeen", ink: .ink2),
            Words(what: "this Mac's programs", part: "thisMac.users", ink: .ink),
        ]
        for item in words {
            let rect = try part(rects, item.part)
            let inked = mostInked(pixels, in: rect, background: rgba(.surface1, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(item.ink, scheme), item.what)
        }
    }

    /// The accent says "agent or bot" and nothing else: a program that is neither has the neutral tile.
    @Test(arguments: NetworkFillTests.schemes)
    func `only an agent's or a bot's mark is on the accent's tile`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme)
        for (place, row) in NetworkSamples.programs.rows.enumerated() {
            let mark = try part(rects, "program.\(place).mark")
            let isAgent = row.actor == .agent || row.actor == .bot
            let fill = isAgent ? over(.accentSoft, .surface1, scheme) : rgba(.surface3, scheme)
            expectFill(pixels, at: CGPoint(x: mark.minX + 2.5, y: mark.midY), fill, "row \(place)")
        }
    }
}
