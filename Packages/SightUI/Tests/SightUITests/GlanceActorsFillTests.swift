// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// What stands under Glance's strip sampled against the color tokens, in light and dark (views.md §5.1, §16.2): the
/// words in their inks on `surface-1`, the accent on an agent's and a bot's tile and nowhere else, and no status color:
/// nothing here is a verdict.
@MainActor
struct GlanceActorsFillTests {
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]

    /// A state drawn, and where its parts are.
    private struct Drawn {
        let pixels: Pixels
        let rects: [String: CGRect]

        func part(_ name: String) throws -> CGRect {
            try #require(rects[name], "\(name) was not drawn")
        }

        /// How many pixels of a rectangle are a color, within 2 of 255 on every channel.
        func count(_ rect: CGRect, of color: [Int]) -> Int {
            let rows = max(0, Int(rect.minY * 2)) ..< min(pixels.height, Int(rect.maxY * 2))
            let columns = max(0, Int(rect.minX * 2)) ..< min(pixels.width, Int(rect.maxX * 2))
            return rows.reduce(0) { sum, row in
                sum + columns.count { column in
                    let start = (row * pixels.width + column) * 4
                    return (0 ..< 3).allSatisfy { abs(Int(pixels.bytes[start + $0]) - color[$0]) <= 2 }
                }
            }
        }
    }

    private func draw(_ name: String, scheme: ColorScheme) throws -> Drawn {
        let shot = try #require(GlanceActorsPreviewContent.shots["glance-actors\(name)"])
        let view = GlanceActorsPreviewContent.content(shot)
        return try Drawn(
            pixels: #require(Pixels(ReferenceImages.render(view, scheme: scheme))),
            rects: FrameCheck.rects(of: view, scheme: scheme)
        )
    }

    // MARK: Text

    /// In each state, the runs of text and the token each is drawn in.
    private static let texts: [String: [String: ColorToken]] = [
        "": ["active.heading": .ink3, "row.0.line": .ink2, "row.2.name": .ink, "online.words": .ink2],
        "-open": [
            "place.1.title": .ink, "place.1.detail": .ink3, "place.1.received": .ink2, "place.1.sent": .ink2,
            "places.more.words": .ink2,
        ],
        "-open-bot": ["places.period": .ink3, "place.2.title": .ink],
        "-open-online": ["program.1.name": .ink, "program.4.detail": .ink2],
        "-much": ["more.words": .ink],
        "-behind": ["notice": .ink2],
        "-empty": ["empty.words": .ink2],
        "-unavailable": ["unavailable.words": .ink],
    ]

    /// Sampled at the most inked pixel, as `GlanceFillTests` does.
    @Test(arguments: schemes)
    func `text is drawn in its token's color on surface-1`(scheme: ColorScheme) throws {
        for (state, parts) in Self.texts {
            let drawn = try draw(state, scheme: scheme)
            for (part, token) in parts {
                let rect = try drawn.part(part)
                let darkest = mostInked(drawn.pixels, in: rect, background: rgba(.surface1, scheme))
                expectPixel(
                    drawn.pixels, column: darkest.column, row: darkest.row, rgba(token, scheme),
                    "\(part) in glance-actors\(state)"
                )
            }
        }
    }

    // MARK: Fills

    @Test(arguments: schemes)
    func `an agent's and a bot's tile take the accent, a program's does not`(scheme: ColorScheme) throws {
        let rows = try draw("", scheme: scheme)
        for place in 0 ..< 4 {
            let tile = try rows.part("row.\(place).tile")
            let inside = CGPoint(x: tile.midX, y: tile.minY + 2)
            expectFill(rows.pixels, at: inside, rgba(.accentSoft, scheme), "row \(place)'s tile")
        }
        let programs = try draw("-open-online", scheme: scheme)
        let tile = try programs.part("program.0.tile")
        expectFill(
            programs.pixels, at: CGPoint(x: tile.midX, y: tile.minY + 2), rgba(.surface3, scheme), "a program's tile"
        )
        #expect(programs.count(tile, of: rgba(.accent, scheme)) == 0)
    }

    @Test(arguments: schemes)
    func `the region is surface-1 with a hairline between its parts`(scheme: ColorScheme) throws {
        let drawn = try draw("-open", scheme: scheme)
        let region = try drawn.part("middle")
        expectFill(drawn.pixels, at: CGPoint(x: 2, y: region.minY + 2), rgba(.surface1, scheme), "the region")
        for name in ["online.divider", "place.0.divider", "place.2.divider"] {
            let line = try drawn.part(name)
            expectFill(drawn.pixels, at: CGPoint(x: line.midX, y: line.minY), rgba(.line, scheme), name)
        }
        let loading = try draw("-loading", scheme: scheme)
        for name in ["skeleton.status", "skeleton.detail"] {
            let block = try loading.part(name)
            expectFill(loading.pixels, at: CGPoint(x: block.midX, y: block.midY), rgba(.surface3, scheme), name)
        }
    }

    /// A calm screen has no status color, and neither has a day that is offline or read less far than now: none of them
    /// is a verdict.
    @Test(arguments: schemes)
    func `no state takes a status color`(scheme: ColorScheme) throws {
        for state in ["", "-open", "-loading", "-empty", "-unavailable", "-offline", "-behind", "-sampled"] {
            let drawn = try draw(state, scheme: scheme)
            let region = try drawn.part("middle")
            for token in [ColorToken.notice, .warn, .danger, .ok] {
                #expect(drawn.count(region, of: rgba(token, scheme)) == 0, "\(token) in glance-actors\(state)")
            }
        }
    }
}
