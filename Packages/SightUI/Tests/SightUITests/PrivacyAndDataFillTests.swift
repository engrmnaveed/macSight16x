// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The tab for privacy and data sampled against the color tokens at 2×, in light and dark (docs/engineering/views.md
/// §20.7): the surfaces, the line between two rows, and each kind of text.
@MainActor
struct PrivacyAndDataFillTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func `the surfaces and lines are their tokens`(scheme: ColorScheme) throws {
        let view = SettingsPreviewContent.privacy()
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        expectFill(pixels, at: CGPoint(x: 2, y: 2), rgba(.surface0, scheme), "the window")
        for name in ["keeping.card", "data.card", "browsers.card", "leaves.card"] {
            let card = try #require(rects[name])
            expectFill(pixels, at: CGPoint(x: card.midX, y: card.minY), rgba(.line, scheme), "\(name)'s edge")
            expectFill(pixels, at: CGPoint(x: card.midX, y: card.minY + 3), rgba(.surface1, scheme), name)
        }
        for name in ["keeping.1", "keeping.2", "keeping.3", "leaves.1", "leaves.ending"] {
            let row = try #require(rects[name])
            expectFill(pixels, at: CGPoint(x: 100, y: row.minY), rgba(.line, scheme), "the line over \(name)")
        }
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `each text is its token`(scheme: ColorScheme) throws {
        let view = SettingsPreviewContent.privacy(
            PrivacyAndDataSamples.page(PrivacyAndDataSamples.deletedWithCopiesLeft)
        )
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        let onTheCards: KeyValuePairs<String, ColorToken> = [
            "keeping.0.name": .ink,
            "keeping.0.caption": .ink2,
            "delete.caption": .ink2,
            // How the record stands is what is new in the row, so it is darker than what the row is for.
            "delete.status": .ink,
            "delete.label": .danger,
            "list.label": .ink,
            "leaves.ending.name": .ink,
            "leaves.ending.note": .ink2,
        ]
        let onTheWindow: KeyValuePairs<String, ColorToken> = [
            "keeping.title": .ink3, "keeping.note": .ink2, "footer": .ink2,
        ]
        for (texts, surface) in [(onTheCards, ColorToken.surface1), (onTheWindow, .surface0)] {
            for (name, ink) in texts {
                let rect = try #require(rects[name], "\(name)")
                let inked = mostInked(pixels, in: rect, background: rgba(surface, scheme))
                expectPixel(pixels, column: inked.column, row: inked.row, rgba(ink, scheme), name)
            }
        }
    }

    /// A status color never stands alone (design system §4): the button that deletes has its octagon before the words.
    @Test(arguments: [ColorScheme.light, .dark])
    func `the button that deletes has its glyph before its words`(scheme: ColorScheme) throws {
        let view = SettingsPreviewContent.privacy()
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        let glyph = try #require(rects["delete.glyph"])
        expectFill(pixels, at: CGPoint(x: glyph.midX, y: glyph.midY), rgba(.danger, scheme), "the octagon")
        #expect(glyph.maxX <= rects["delete.label"]?.minX ?? 0)
        #expect(rects["list.glyph"] == nil)
    }
}
