// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The General tab sampled against the color tokens at 2×, in light and dark (docs/engineering/views.md §17.5): the
/// surfaces, the cards' edge and the line between two rows, and each kind of text.
@MainActor
struct GeneralSettingsFillTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func `the surfaces and lines are their tokens`(scheme: ColorScheme) throws {
        let view = SettingsPreviewContent.general()
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        expectFill(pixels, at: CGPoint(x: 2, y: 2), rgba(.surface0, scheme), "the window")
        for name in ["startup.card", "appearance.card", "updates.card", "about.card"] {
            let card = try #require(rects[name])
            expectFill(pixels, at: CGPoint(x: card.midX, y: card.minY), rgba(.line, scheme), "\(name)'s edge")
            expectFill(pixels, at: CGPoint(x: card.midX, y: card.minY + 3), rgba(.surface1, scheme), name)
        }
        for name in ["updates.version", "licenses"] {
            let row = try #require(rects[name])
            expectFill(pixels, at: CGPoint(x: 100, y: row.minY), rgba(.line, scheme), "the line over \(name)")
        }
        // The mark's first cell is lit and the last of its first row is not.
        let mark = try #require(rects["source.mark"])
        expectFill(pixels, at: CGPoint(x: mark.minX + 3, y: mark.minY + 3), rgba(.cellOn, scheme), "a lit cell")
        expectFill(
            pixels,
            at: CGPoint(x: mark.maxX - 4, y: mark.minY + 3),
            over(.cellOff, .surface1, scheme),
            "an unlit cell"
        )
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `each text is its token`(scheme: ColorScheme) throws {
        let view = SettingsPreviewContent.general(.notAdded, appearance: .dark)
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        for text in [
            Inked("startup.title", .ink3, on: .surface0),
            Inked("login.name", .ink, on: .surface1),
            Inked("login.caption", .ink2, on: .surface1),
            Inked("appearance.row.name", .ink, on: .surface1),
            Inked("appearance.label.system", .ink2, on: .surface2),
            Inked("appearance.label.dark", .ink, on: .accentSoft),
            Inked("updates.automatic.caption", .ink2, on: .surface1),
            Inked("updates.version.name", .ink, on: .surface1),
            Inked("updates.version.caption", .ink2, on: .surface1),
            Inked("source.caption", .ink2, on: .surface1),
            Inked("source.link", .ink, on: .surface1),
            Inked("licenses.caption", .ink2, on: .surface1),
        ] {
            let rect = try #require(rects[text.name], "\(text.name)")
            let inked = mostInked(pixels, in: rect, background: rgba(text.surface, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(text.ink, scheme), text.name)
        }
    }

    /// A text by its probe, the token it is drawn in, and the one it stands on.
    private struct Inked {
        let name: String
        let ink: ColorToken
        let surface: ColorToken

        init(_ name: String, _ ink: ColorToken, on surface: ColorToken) {
            self.name = name
            self.ink = ink
            self.surface = surface
        }
    }
}
