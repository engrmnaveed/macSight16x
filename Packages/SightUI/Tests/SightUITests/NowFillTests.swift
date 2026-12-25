// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The Now page sampled against the color tokens, in light and dark (views.md §5.1, §16.4): the words in their inks,
/// the card on `surface-1` and the lines on the page's `surface-0`, the accent on an agent's and a bot's mark and
/// nowhere else, and no status color but that of a line's own lead word.
@MainActor
struct NowFillTests {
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

    private func draw(_ name: String, scheme: ColorScheme, increasedContrast: Bool = false) throws -> Drawn {
        let view = try NowPreviewContent.content(#require(NowPreviewContent.shots["now-\(name)"]))
        return try Drawn(
            pixels: WindowCheck.pixels(of: view, scheme: scheme, increasedContrast: increasedContrast),
            rects: WindowCheck.rects(of: view, scheme: scheme, increasedContrast: increasedContrast)
        )
    }

    // MARK: Text

    /// In each state, the runs of text, the token each is drawn in and what it stands on.
    private static let texts: [String: [String: (ink: ColorToken, ground: ColorToken)]] = [
        "b1": [
            "status.sentence": (.ink, .surface0), "status.detail": (.ink2, .surface0),
            "actors.heading": (.ink3, .surface0), "row.0.name": (.ink, .surface1),
            "row.0.project": (.ink3, .surface1), "row.0.length": (.ink3, .surface1),
            "row.0.sentence": (.ink2, .surface1), "row.0.places": (.ink3, .surface1),
            "lines.heading": (.ink3, .surface0), "lines.link": (.ink, .surface0),
            "entry.0.sentence": (.ink, .surface0), "entry.0.time": (.ink3, .surface0),
            "tile.0.label": (.ink3, .surface0), "tile.0.value": (.ink, .surface0),
        ],
        "first-look": ["entry.3.sentence": (.ink2, .surface0)],
        "much": ["more.words": (.ink, .surface1)],
        "behind": ["notice": (.ink2, .surface0)],
        "empty": ["empty.words": (.ink2, .surface1)],
        "unavailable": ["unavailable.words": (.ink, .surface1)],
    ]

    /// Sampled at the most inked pixel, as `GlanceFillTests` does.
    @Test(arguments: schemes)
    func `text is drawn in its token's color on its surface`(scheme: ColorScheme) throws {
        for (state, parts) in Self.texts {
            let drawn = try draw(state, scheme: scheme)
            for (part, colors) in parts {
                let darkest = try mostInked(
                    drawn.pixels, in: drawn.part(part), background: rgba(colors.ground, scheme)
                )
                expectPixel(
                    drawn.pixels, column: darkest.column, row: darkest.row, rgba(colors.ink, scheme),
                    "\(part) in now-\(state)"
                )
            }
        }
    }

    // MARK: Fills

    @Test(arguments: schemes)
    func `the card is surface-1, and the lines stand on the page`(scheme: ColorScheme) throws {
        let drawn = try draw("b1", scheme: scheme)
        let (card, row, entry) = try (drawn.part("card"), drawn.part("row.0"), drawn.part("entry.0"))
        expectFill(drawn.pixels, at: CGPoint(x: row.midX, y: row.minY + 4), rgba(.surface1, scheme), "the card")
        expectFill(drawn.pixels, at: CGPoint(x: card.maxX + 8, y: row.midY), rgba(.surface0, scheme), "the page")
        expectFill(drawn.pixels, at: CGPoint(x: entry.midX, y: entry.minY + 4), rgba(.surface0, scheme), "a line")
        for name in ["row.1.line", "entry.0.line", "lines.end", "vitals.line"] {
            let line = try drawn.part(name)
            expectFill(drawn.pixels, at: CGPoint(x: line.midX, y: line.minY), rgba(.line, scheme), name)
        }
        let tile = try drawn.part("tile.1")
        expectFill(drawn.pixels, at: CGPoint(x: tile.minX, y: tile.midY), rgba(.line, scheme), "between two vitals")
    }

    @Test(arguments: schemes)
    func `an agent's and a bot's mark take the accent, and nothing else does`(scheme: ColorScheme) throws {
        let drawn = try draw("b1", scheme: scheme)
        for name in ["row.0.tile", "row.2.tile", "entry.0.mark"] {
            let tile = try drawn.part(name)
            expectFill(
                drawn.pixels, at: CGPoint(x: tile.midX, y: tile.minY + 2), rgba(.accentSoft, scheme), name
            )
        }
        for name in ["lines.link", "row.0.words", "entry.0.sentence", "vitals", "status"] {
            #expect(try drawn.count(drawn.part(name), of: rgba(.accent, scheme)) == 0, "\(name)")
        }
        // macOS's line, the stretch in which Sight was not running, and an ordinary app's line, "Mail".
        for (state, place) in [("first-look", 2), ("first-look", 3), ("sampled", 1)] {
            let drawn = try draw(state, scheme: scheme)
            let mark = try drawn.part("entry.\(place).mark")
            expectFill(
                drawn.pixels, at: CGPoint(x: mark.midX, y: mark.minY + 2), rgba(.surface3, scheme),
                "mark \(place) of \(state)"
            )
            for token in [ColorToken.accent, .accentSoft] {
                #expect(drawn.count(mark, of: rgba(token, scheme)) == 0, "\(token) in mark \(place) of \(state)")
            }
        }
    }

    /// The badge at a mark's corner stands on a circle of what is under it, which is the page here and not a card.
    @Test(arguments: schemes)
    func `a line's badge stands on the page's color`(scheme: ColorScheme) throws {
        let drawn = try draw("b1", scheme: scheme)
        let mark = try drawn.part("entry.0.mark")
        let badge = CGRect(x: mark.maxX - 6.8, y: mark.maxY - 6.8, width: 10, height: 10)
        #expect(drawn.count(badge, of: rgba(.accent, scheme)) > 0)
        #expect(drawn.count(badge, of: rgba(.surface0, scheme)) > 0)
        if rgba(.surface0, scheme) != rgba(.surface1, scheme) {
            #expect(drawn.count(badge, of: rgba(.surface1, scheme)) == 0)
        }
    }

    /// A calm page has no status color, and neither has one that is offline or read less far than now. A line's lead
    /// word has its own, as in Activity.
    @Test(arguments: schemes)
    func `no state takes a status color, but a line's lead word`(scheme: ColorScheme) throws {
        for state in ["b1", "loading", "empty", "unavailable", "much", "sampled", "behind"] {
            let drawn = try draw(state, scheme: scheme)
            for token in [ColorToken.notice, .warn, .danger, .ok] {
                #expect(try drawn.count(drawn.part("content"), of: rgba(token, scheme)) == 0, "\(token) in \(state)")
            }
        }
        let lead = try draw("first-look", scheme: scheme)
        #expect(try lead.count(lead.part("entry.0"), of: rgba(.notice, scheme)) > 0)
        #expect(try lead.count(lead.part("actors"), of: rgba(.notice, scheme)) == 0)
    }

    @Test(arguments: schemes)
    func `with Increase Contrast the card's outline is stronger`(scheme: ColorScheme) throws {
        for (stronger, token) in [(false, ColorToken.line), (true, .lineStrong)] {
            let drawn = try draw("b1", scheme: scheme, increasedContrast: stronger)
            let card = try drawn.part("card")
            expectFill(drawn.pixels, at: CGPoint(x: card.midX, y: card.minY), rgba(token, scheme), "the outline")
        }
    }
}
