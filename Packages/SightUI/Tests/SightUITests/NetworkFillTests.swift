// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The destinations card's fills sampled against the color tokens, in light and dark and with Increase Contrast
/// (views.md §5.1, §15): the header on `surface-2`, the rows on `surface-1` with a `line` hairline above each group,
/// the words in their inks, each status in its color with its glyph and its word, the marks' tiles, the card's
/// outline. Each is sampled where a rendered rectangle says the part is, at 2×, within 2 of 255 on every channel.
@MainActor
struct NetworkFillTests {
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]

    private func render(
        _ ledger: NetworkLedger = NetworkSamples.ledger,
        scheme: ColorScheme,
        contrast: Bool = false
    ) throws -> (pixels: Pixels, rects: [String: CGRect]) {
        let view = NetworkPreviewContent.content(NetworkSamples.card(ledger))
        return try (
            WindowCheck.pixels(of: view, scheme: scheme, increasedContrast: contrast),
            WindowCheck.rects(of: view, scheme: scheme, increasedContrast: contrast)
        )
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    private func place(_ id: String) -> Int {
        NetworkGeometryTests.place(id)
    }

    @Test(arguments: schemes)
    func `the header is surface-2 and the rows surface-1, a hairline above each group`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme)
        let card = try part(rects, "card")
        let header = try part(rects, "header")
        expectFill(pixels, at: CGPoint(x: card.maxX - 20, y: header.midY), rgba(.surface2, scheme), "the header")
        let row = try part(rects, "row.0")
        expectFill(pixels, at: CGPoint(x: card.maxX - 20, y: row.midY), rgba(.surface1, scheme), "a row's fill")
        expectFill(pixels, at: CGPoint(x: card.minX - 10, y: row.midY), rgba(.surface0, scheme), "outside the card")
        let line = try part(rects, "row.\(place("github")).line")
        let rule = over(.line, .surface1, scheme)
        expectFill(pixels, at: CGPoint(x: line.midX, y: line.minY), rule, "a group's hairline")
        // Inside a group no hairline: the top of PyPI's row, under npm's.
        let inside = try part(rects, "row.\(place("pypi"))")
        expectFill(pixels, at: CGPoint(x: line.midX, y: inside.minY), rgba(.surface1, scheme), "no hairline in a group")
    }

    /// One part of the sample ledger and the ink its words are in.
    private struct Words {
        let what: String
        let part: String
        let ink: ColorToken
    }

    /// The text's color, at the pixel farthest from the row's fill, where a stem covers a whole pixel.
    @Test(arguments: schemes)
    func `each cell's words are in their ink`(scheme: ColorScheme) throws {
        // Under the sample day's rows, the two amounts that a day with a gap in it does not have.
        let sent = NetworkSamples.place(
            "nothing-sent", "upload.example-host.example",
            users: NetworkSamples.users([.agent], "Claude Code"), data: NetworkSamples.nothingSent
        )
        let ledger = NetworkLedger(rows: NetworkSamples.rows + [sent, NetworkSamples.wholeRow])
        let nothing = NetworkSamples.rows.count
        let (pixels, rects) = try render(ledger, scheme: scheme)
        let background = rgba(.surface1, scheme)
        let anthropic = try part(rects, "row.0.service")
        let name = CGRect(x: anthropic.minX, y: anthropic.minY, width: 36, height: anthropic.height)
        let owner = CGRect(x: anthropic.maxX - 40, y: anthropic.minY, width: 40, height: anthropic.height)
        for (what, rect) in [("a service's name", name), ("its owner", owner)] {
            let token = what == "its owner" ? ColorToken.ink3 : .ink
            let inked = mostInked(pixels, in: rect, background: background)
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(token, scheme), what)
        }
        let drop = place("files-drop"), another = place("another-account"), gmail = place("gmail")
        let words = [
            Words(what: "the category's name", part: "row.0.category", ink: .ink3),
            Words(what: "a host's title", part: "row.\(drop).title", ink: .ink),
            Words(what: "what the host is", part: "row.\(drop).detail", ink: .ink2),
            Words(what: "another account's address", part: "row.\(another).detail", ink: .ink2),
            Words(what: "another account's title", part: "row.\(another).title", ink: .ink),
            Words(what: "a total", part: "row.\(nothing + 1).data", ink: .ink),
            Words(what: "at least", part: "row.\(gmail).data", ink: .ink),
            Words(what: "nothing sent", part: "row.\(nothing).data", ink: .ink2),
            Words(what: "not known", part: "row.\(drop).data", ink: .ink3),
            Words(what: "first seen", part: "row.0.firstSeen", ink: .ink2),
        ]
        for item in words {
            let rect = try part(rects, item.part)
            let inked = mostInked(pixels, in: rect, background: background)
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(item.ink, scheme), item.what)
        }
        let header = try part(rects, "header.service")
        let title = mostInked(pixels, in: header, background: rgba(.surface2, scheme))
        expectPixel(pixels, column: title.column, row: title.row, rgba(.ink3, scheme), "a column's title")
    }

    /// The category's symbol is in `ink-2`, the name beside it in `ink-3`.
    @Test(arguments: schemes)
    func `the category's symbol is ink-2`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme)
        for id in ["anthropic", "this-mac", "another-account"] {
            let symbol = try part(rects, "row.\(place(id)).symbol")
            let inked = mostInked(pixels, in: symbol, background: rgba(.surface1, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(.ink2, scheme), "\(id)'s symbol")
        }
    }

    /// A status in a status color is never without its glyph and its word, both in the color: New in `notice`, Held
    /// in `warn`, Stopped and Stopped by you in `danger`; the neutral statuses in `ink-3`, In scope and Allowed with a
    /// check.
    @Test(arguments: schemes)
    func `each status is a glyph and a word in its color`(scheme: ColorScheme) throws {
        let ledger = NetworkLedger(rows: NetworkSamples.rows + [NetworkSamples.heldRow])
        let (pixels, rects) = try render(ledger, scheme: scheme)
        for (id, token) in [
            ("toolchain-telemetry", ColorToken.notice), ("held", .warn), ("files-drop", .danger),
            ("anthropic", .ink3), ("gmail", .ink3),
        ] {
            let place = try #require(ledger.rows.firstIndex { $0.id.rawValue == id }, "\(id)")
            let glyph = try part(rects, "row.\(place).glyph")
            let word = try part(rects, "row.\(place).word")
            for (what, rect) in [("glyph", glyph), ("word", word)] {
                let inked = mostInked(pixels, in: rect, background: rgba(.surface1, scheme))
                expectPixel(pixels, column: inked.column, row: inked.row, rgba(token, scheme), "\(id)'s \(what)")
            }
        }
        let seenOnly = try part(rects, "row.\(place("another-account")).word")
        let inked = mostInked(pixels, in: seenOnly, background: rgba(.surface1, scheme))
        expectPixel(pixels, column: inked.column, row: inked.row, rgba(.ink3, scheme), "Seen only's word")
    }

    /// Every status in a color has a glyph; the rule is held where the status is chosen.
    @Test func `a status in a color always has a glyph, and its weight is 600`() {
        for status in NetworkStatus.allCases {
            #expect(!status.isNotable || status.symbol != nil, "\(status)")
            #expect(status.weight == (status.isNotable ? .semibold : .regular), "\(status)")
        }
        #expect(NetworkStatus.allCases.filter(\.isNotable) == [.new, .noted, .held, .stopped, .stoppedByYou])
        for status in [NetworkStatus.inScope, .allowed, .seenOnly] {
            #expect(status.ink == SightColor.ink3, "\(status) is neutral")
        }
        for (status, notice) in [
            (NetworkStatus.new, ActivityLine.Notice.new), (.noted, .new), (.held, .held),
            (.stopped, .stopped), (.stoppedByYou, .stopped),
        ] {
            #expect(status.ink == ActivityLead.color(notice) && status.symbol == ActivityLead.symbol(notice))
        }
        #expect(NetworkStatus.inScope.symbol == "checkmark" && NetworkStatus.allowed.symbol == "checkmark")
        #expect(NetworkStatus.seenOnly.symbol == nil)
    }

    /// An agent's tile is `accent-soft`, any other `surface-3`, as the timeline's (`ActivityActorMark`).
    @Test(arguments: schemes)
    func `the marks are the timeline's tiles`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(scheme: scheme)
        for id in ["npm", "gmail"] {
            let mark = try part(rects, "row.\(place(id)).mark.0")
            let fill = rgba(.accentSoft, scheme)
            expectFill(pixels, at: CGPoint(x: mark.minX + 2.5, y: mark.midY), fill, "an agent's tile")
        }
        // Mail is an app; aider, the first of Anthropic's, may be an agent and is not called one.
        for name in ["row.\(place("gmail")).mark.1", "row.\(place("anthropic")).mark.0"] {
            let mark = try part(rects, name)
            let fill = rgba(.surface3, scheme)
            expectFill(pixels, at: CGPoint(x: mark.minX + 2.5, y: mark.midY), fill, "\(name): not an agent's tile")
        }
    }

    /// With Increase Contrast the card's outline is `line-strong`, an agent's tile gains a `line-strong` outline, and
    /// the status colors keep their color; without it the card's outline is `line`.
    @Test(arguments: schemes)
    func `with Increase Contrast the outlines are line-strong`(scheme: ColorScheme) throws {
        let (strong, rects) = try render(scheme: scheme, contrast: true)
        let (plain, _) = try render(scheme: scheme)
        let card = try part(rects, "card")
        let row = try part(rects, "row.0")
        let edge = (column: Int(card.minX * 2), row: Int(row.midY * 2))
        let outline = over(.lineStrong, .surface1, scheme)
        expectPixel(strong, column: edge.column, row: edge.row, outline, "the outline")
        expectPixel(plain, column: edge.column, row: edge.row, over(.line, .surface1, scheme), "the plain outline")
        let mark = try part(rects, "row.\(place("npm")).mark.0")
        let tile = (column: Int(mark.minX * 2), row: Int(mark.midY * 2))
        let tileOutline = over(.lineStrong, .accentSoft, scheme)
        expectPixel(strong, column: tile.column, row: tile.row, tileOutline, "the tile's outline")
        let new = try part(rects, "row.\(place("toolchain-telemetry")).word")
        let inked = mostInked(strong, in: new, background: rgba(.surface1, scheme))
        expectPixel(strong, column: inked.column, row: inked.row, rgba(.notice, scheme), "New keeps its color")
    }
}
