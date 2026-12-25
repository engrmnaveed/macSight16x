// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The help sampled against the color tokens at 2×, in light and dark (docs/engineering/views.md §21.3): the surfaces,
/// each kind of text, and the page that is chosen in the list.
@MainActor
struct HelpFillTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func `each text of a page is its token on a solid surface`(scheme: ColorScheme) throws {
        let view = HelpPreviewContent.page(.keeps)
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        expectFill(pixels, at: CGPoint(x: 2, y: 2), rgba(.surface0, scheme), "the page")
        let table = try #require(rects["section.1.0"])
        expectFill(pixels, at: CGPoint(x: table.midX, y: table.minY), rgba(.line, scheme), "the table's edge")
        expectFill(pixels, at: CGPoint(x: table.midX, y: table.minY + 3), rgba(.surface1, scheme), "the table")
        let inks: KeyValuePairs<String, ColorToken> = [
            "page.title": .ink, "page.summary": .ink2, "section.0.0": .ink, "section.0.1": .ink,
            "section.1.heading": .ink,
        ]
        for (name, ink) in inks {
            let rect = try #require(rects[name], "\(name)")
            let inked = mostInked(pixels, in: rect, background: rgba(.surface0, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(ink, scheme), name)
        }
    }

    /// The accent is for what is chosen: one row, and nothing else of the help.
    @Test(arguments: [ColorScheme.light, .dark])
    func `the page that is shown is marked in the list, and no other`(scheme: ColorScheme) throws {
        let view = HelpPreviewContent.list(HelpSamples.content, shown: .leaves)
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        let marked = over(.accentSoft, .surface0, scheme)
        for page in HelpSamples.Page.allCases {
            let row = try #require(rects["list.\(page)"], "\(page)")
            // Beside the title's end, where the row has nothing but its fill.
            let point = CGPoint(x: row.maxX - 3, y: row.midY)
            expectFill(pixels, at: point, page == .leaves ? marked : rgba(.surface0, scheme), "\(page)")
        }
        for name in ["introduction", "credit"] {
            let inked = try mostInked(pixels, in: #require(rects[name]), background: rgba(.surface0, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(.ink2, scheme), name)
        }
    }
}
