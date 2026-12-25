// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The tint of the row under the pointer, sampled against the color tokens in light and dark (views.md §5.1, §16.2):
/// `surface-3` over the whole row that a click opens (A3: `.row.can:hover`), over nothing beside it, and never under a
/// row with nothing to open. An image has no pointer, so `rowUnderPointer` names the row that is drawn so.
@MainActor
struct RowClickFillTests {
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]

    /// A view with one row drawn as under the pointer, or none.
    private func draw(
        _ view: some View, pointed: String?, scheme: ColorScheme
    ) throws -> (rects: [String: CGRect], pixels: Pixels) {
        let view = view.environment(\.rowUnderPointer, pointed)
        return try (
            FrameCheck.rects(of: view, scheme: scheme),
            #require(Pixels(ReferenceImages.render(view, scheme: scheme)))
        )
    }

    private func region(_ actors: GlanceActors) throws -> some View {
        try #require(GlanceActorsRegion(actors, actions: GlanceActorsPreviewContent.everything))
    }

    // MARK: Glance

    @Test(arguments: schemes, ["row.0", "row.3", "more", "online.row"])
    func `the row under the pointer is tinted from edge to edge, and no other`(
        scheme: ColorScheme, pointed: String
    ) throws {
        let (rects, pixels) = try draw(region(GlanceActorsSamples.veryMuch), pointed: pointed, scheme: scheme)
        for name in ["row.0", "row.1", "row.2", "row.3", "more", "online.row"] {
            let row = try #require(rects[name])
            let fill = rgba(name == pointed ? .surface3 : .surface1, scheme)
            for side in [row.minX + 1, row.maxX - 2] {
                expectFill(pixels, at: CGPoint(x: side, y: row.midY), fill, "\(name) with \(pointed) pointed at")
            }
            // `.row`: `border-radius: 8px`.
            for corner in [CGPoint(x: row.minX, y: row.minY), CGPoint(x: row.maxX - 0.5, y: row.maxY - 0.5)] {
                expectFill(pixels, at: corner, rgba(.surface1, scheme), "a corner of \(name)")
            }
        }
    }

    /// The tint says what a click opens or closes, which is the row and not what it already shows.
    @Test(arguments: schemes)
    func `an open row is tinted and its places are not`(scheme: ColorScheme) throws {
        let (rects, pixels) = try draw(region(GlanceActorsSamples.claudeCodeOpen), pointed: "row.0", scheme: scheme)
        let (row, places) = try (#require(rects["row.0"]), #require(rects["row.0.places"]))
        expectFill(pixels, at: CGPoint(x: row.minX + 1, y: row.midY), rgba(.surface3, scheme), "the row")
        for height in [places.minY + 0.5, places.midY, places.maxY - 1] {
            expectFill(pixels, at: CGPoint(x: row.minX + 20, y: height), rgba(.surface1, scheme), "beside its places")
        }
    }

    /// The badge of a tile stands on a circle cut out of it in the color of what is behind (B6: `--under`).
    @Test(arguments: schemes)
    func `a badge is cut out of its tile in the row's own color`(scheme: ColorScheme) throws {
        for (pointed, under) in [(nil, ColorToken.surface1), ("row.0", .surface3)] as [(String?, ColorToken)] {
            let (rects, pixels) = try draw(region(GlanceActorsSamples.withApps), pointed: pointed, scheme: scheme)
            for (name, color) in [("row.0.tile", under), ("row.1.tile", .surface1)] {
                let tile = try #require(rects[name])
                // Between two points of the spark, inside the circle.
                let beside = CGPoint(x: tile.maxX + 1.5, y: tile.maxY + 1.5)
                expectFill(pixels, at: beside, rgba(color, scheme), "\(name) with \(pointed ?? "nothing") pointed at")
            }
        }
    }

    @Test(arguments: schemes)
    func `a row with nothing to open is drawn the same under the pointer`(scheme: ColorScheme) throws {
        let actors = GlanceActors.listed(GlanceActorList(
            rows: [GlanceActorRow(id: AgentRow.Identity(1), kind: .agent, name: GlanceActorsSamples.name("Codex"))],
            online: GlanceOnline(line: "macOS is also online.")
        ))
        let calm = try bytes(region(actors), pointed: nil, scheme: scheme)
        for name in ["row.0", "online.row"] {
            #expect(try bytes(region(actors), pointed: name, scheme: scheme) == calm, "\(name)")
        }
        let users = RowClickTests.topUsers(open: .constant([]))
        let still = try bytes(users, pointed: nil, scheme: scheme)
        #expect(try bytes(users, pointed: "topUsers.row.1", scheme: scheme) == still)
        #expect(try bytes(users, pointed: "topUsers.row.0", scheme: scheme) != still)
    }

    /// Every pixel, drawn without the GPU, whose first drawings of a process differ by 1 of 255 (views.md §5.2).
    private func bytes(_ view: some View, pointed: String?, scheme: ColorScheme) throws -> [UInt8] {
        let view = view.environment(\.rowUnderPointer, pointed)
        return try #require(Pixels(ReferenceImages.render(view, scheme: scheme, drawing: .coreGraphics))).bytes
    }

    // MARK: The dropdowns

    /// A dropdown's rows stand between hairlines over its whole width (A7: `.tr`), and so does their tint.
    @Test(arguments: schemes)
    func `an app's row is tinted over the dropdown's width, under its line`(scheme: ColorScheme) throws {
        let users = RowClickTests.topUsers(open: .constant(DropdownSamples.cpuOpen))
        let (rects, pixels) = try draw(users, pointed: "topUsers.row.0", scheme: scheme)
        let (row, next) = try (#require(rects["topUsers.row.0"]), #require(rects["topUsers.row.1"]))
        #expect(row.minX == 0 && row.width == GlanceLayout.contentWidth)
        for side in [row.minX, row.maxX - 0.5] {
            expectFill(pixels, at: CGPoint(x: side, y: row.minY), rgba(.line, scheme), "the line over the row")
            for height in [row.minY + 1, row.midY, row.maxY - 0.5] {
                expectFill(pixels, at: CGPoint(x: side, y: height), rgba(.surface3, scheme), "the row")
            }
            // The processes of the open app stand between the two rows.
            expectFill(pixels, at: CGPoint(x: side, y: row.maxY + 10), rgba(.surface1, scheme), "a process")
            expectFill(pixels, at: CGPoint(x: side, y: next.midY), rgba(.surface1, scheme), "the next row")
        }
    }

    /// A bar's track is `surface-3`, which is the tint: there it is `surface-1`, so what the bar is a share of shows.
    @Test(arguments: schemes)
    func `the track of a bar shows on the tint too`(scheme: ColorScheme) throws {
        let users = RowClickTests.topUsers(open: .constant([]))
        for (pointed, track) in [(nil, ColorToken.surface3), ("topUsers.row.0", .surface1)] as [(String?, ColorToken)] {
            let (rects, pixels) = try draw(users, pointed: pointed, scheme: scheme)
            let bar = try #require(rects["topUsers.row.0.bar"])
            expectFill(pixels, at: CGPoint(x: bar.minX + 3, y: bar.midY), rgba(.ink3, scheme), "the share")
            expectFill(pixels, at: CGPoint(x: bar.maxX - 4, y: bar.midY), rgba(track, scheme), "the track")
            let other = try #require(rects["topUsers.row.2.bar"])
            expectFill(pixels, at: CGPoint(x: other.maxX - 4, y: other.midY), rgba(.surface3, scheme), "another row's")
        }
    }

    // MARK: The Now page

    /// The line for the rest is the last of its card, whose corners are rounder than a row's.
    @Test(arguments: schemes)
    func `the tint of the Now page's line for the rest keeps to its card`(scheme: ColorScheme) throws {
        let page = { (pointed: String?) in
            NowPreviewContent.content(NowPreviewContent.Shot(page: NowSamples.veryMuch, pointed: pointed))
        }
        let rects = WindowCheck.rects(of: page("more"), scheme: scheme)
        let (card, more) = try (#require(rects["card"]), #require(rects["more"]))
        #expect(abs(more.maxY - card.maxY) <= 0.5 && more.minX == card.minX && more.maxX == card.maxX)
        let calm = try WindowCheck.pixels(of: page(nil), scheme: scheme)
        let pixels = try WindowCheck.pixels(of: page("more"), scheme: scheme)
        for side in [more.minX + 2, more.maxX - 3] {
            expectFill(pixels, at: CGPoint(x: side, y: more.minY + 1), rgba(.surface3, scheme), "its top corner")
            expectFill(pixels, at: CGPoint(x: side, y: more.midY), rgba(.surface3, scheme), "the line for the rest")
            let corner = (column: Int(side * 2), row: Int((card.maxY - 2.5) * 2))
            #expect(pixels[corner.column, corner.row] == calm[corner.column, corner.row], "outside the card")
        }
    }
}
