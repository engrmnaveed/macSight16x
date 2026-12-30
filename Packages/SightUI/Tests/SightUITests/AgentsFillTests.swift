// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The Agents list's fills sampled against the color tokens, in light, dark and with Increase Contrast (views.md
/// §5.1, §14.4): the card on the content area, the hairlines, each kind of tile with its badge at each size, a
/// possible agent's chip, the exposure's triangle, the inks of every line, and that the accent is only an agent's or
/// a bot's and a status color only a notice's, a hold's, a stop's or an exposure's. Each is sampled where a rendered
/// rectangle says the part is, at 2×, within 2 of 255 on every channel.
@MainActor
struct AgentsFillTests {
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]
    nonisolated static let contrasts = [false, true]

    private func render(
        _ page: AgentsPage?,
        scheme: ColorScheme,
        contrast: Bool = false,
        actions: AgentsActions = .none,
        open: Set<AgentsGroup.Kind> = []
    ) throws -> (pixels: Pixels, rects: [String: CGRect]) {
        let view = AgentsPreviewContent.content(page, actions: actions, open: open)
        return try (
            WindowCheck.pixels(of: view, scheme: scheme, increasedContrast: contrast),
            WindowCheck.rects(of: view, scheme: scheme, increasedContrast: contrast)
        )
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    /// Whether any pixel of a rectangle (in points) is a color, within a tolerance on every channel.
    static func contains(_ pixels: Pixels, in rect: CGRect, _ color: [Int], tolerance: Int = 3) -> Bool {
        for row in Int(rect.minY * 2) ..< Int(rect.maxY * 2) {
            for column in Int(rect.minX * 2) ..< Int(rect.maxX * 2) {
                guard let pixel = pixels[column, row] else {
                    continue
                }
                if zip(pixel.prefix(3), color).allSatisfy({ abs($0 - $1) <= tolerance }) {
                    return true
                }
            }
        }
        return false
    }

    // MARK: The card

    @Test(arguments: schemes)
    func `the card is surface-1 on surface-0, with a hairline above each row`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(.list(AgentsSamples.list), scheme: scheme)
        let row = try part(rects, "row.0")
        expectFill(pixels, at: CGPoint(x: row.maxX - 8, y: row.midY), rgba(.surface1, scheme), "the card's fill")
        expectFill(pixels, at: CGPoint(x: 10, y: 10), rgba(.surface0, scheme), "the content area")
        for place in 0 ..< 4 {
            let line = try part(rects, "row.\(place).line")
            expectFill(pixels, at: CGPoint(x: line.midX, y: line.minY), over(.line, .surface1, scheme), "the hairline")
            expectFill(
                pixels, at: CGPoint(x: line.midX, y: line.minY + 1), rgba(.surface1, scheme), "the row under it"
            )
        }
        let others = try part(rects, "others")
        let inside = CGPoint(x: others.maxX - 40, y: others.midY)
        expectFill(pixels, at: inside, rgba(.surface1, scheme), "the card of everything else")
    }

    @Test(arguments: schemes, contrasts)
    func `the card's outline is line, and line-strong with Increase Contrast`(
        scheme: ColorScheme,
        contrast: Bool
    ) throws {
        let (pixels, rects) = try render(.list(AgentsSamples.list), scheme: scheme, contrast: contrast)
        let card = try part(rects, "card")
        let outline = over(contrast ? .lineStrong : .line, .surface0, scheme)
        // The outline is drawn on the card's edge, inside it by half a point; a straight stretch at mid height.
        expectPixel(pixels, column: Int(card.minX * 2), row: Int(card.midY * 2), outline, "the card's outline")
    }

    // MARK: Tiles

    /// Each kind of tile at each size, on `surface-0`: an agent's and a bot's `accent-soft` with a badge on a
    /// `surface-1` circle half the side; anything else's `surface-3` with a `line` outline and no badge.
    @Test(arguments: schemes)
    func `each kind of tile has its fill and its badge at every size`(scheme: ColorScheme) throws {
        let sizes = AgentsLayout.TileSize.allCases
        let kinds = AgentTile.Kind.allCases
        let sheet = VStack(alignment: .leading, spacing: 20) {
            ForEach(Array(kinds.enumerated()), id: \.offset) { row, kind in
                HStack(spacing: 20) {
                    ForEach(Array(sizes.enumerated()), id: \.offset) { column, size in
                        AgentTile(kind: kind, size: size, under: SightColor.surface1)
                            .frameProbe("tile.\(row).\(column)")
                    }
                }
            }
        }
        .padding(20)
        .background(SightColor.surface0)
        let pixels = try WindowCheck.pixels(of: sheet, scheme: scheme)
        let rects = WindowCheck.rects(of: sheet, scheme: scheme)
        for (row, kind) in kinds.enumerated() {
            for (column, size) in sizes.enumerated() {
                let side = size.rawValue
                let tile = try part(rects, "tile.\(row).\(column)")
                #expect(tile.width == side && tile.height == side, "\(kind) at \(side)")
                let inside = CGPoint(x: tile.minX + side * 0.15, y: tile.minY + side * 0.15)
                let tileFill = kind.isAccented ? ColorToken.accentSoft : .surface3
                expectFill(pixels, at: inside, rgba(tileFill, scheme), "\(kind) at \(side)")
                // The corner is cut at 0.24 of the side: its outermost pixel is the sheet's.
                expectFill(
                    pixels, at: CGPoint(x: tile.minX + 0.25, y: tile.minY + 0.25), rgba(.surface0, scheme),
                    "the corner of \(kind) at \(side)"
                )
                // The badge's circle: centre at the corner's overhang less its radius, side 0.5 across.
                let centre = CGPoint(x: tile.maxX - side * 0.09, y: tile.maxY - side * 0.09)
                let inCircle = CGPoint(x: centre.x + side * 0.21, y: centre.y)
                let pastCircle = CGPoint(x: centre.x + side * 0.29, y: centre.y)
                if kind.isAccented {
                    expectFill(pixels, at: inCircle, rgba(.surface1, scheme), "the badge's circle, \(kind) at \(side)")
                    expectFill(pixels, at: pastCircle, rgba(.surface0, scheme), "past the badge, \(kind) at \(side)")
                } else {
                    expectFill(pixels, at: inCircle, rgba(.surface0, scheme), "no badge, \(kind) at \(side)")
                }
            }
        }
    }

    @Test(arguments: schemes, contrasts)
    func `an agent's tile has a line-strong outline only with Increase Contrast, any other a line outline`(
        scheme: ColorScheme,
        contrast: Bool
    ) throws {
        let sheet = HStack(spacing: 20) {
            AgentTile(kind: .agent, size: .row).frameProbe("agent")
            AgentTile(kind: .neutral, size: .row).frameProbe("neutral")
        }
        .padding(20)
        .background(SightColor.surface0)
        let pixels = try WindowCheck.pixels(of: sheet, scheme: scheme, increasedContrast: contrast)
        let rects = WindowCheck.rects(of: sheet, scheme: scheme, increasedContrast: contrast)
        let agent = try part(rects, "agent")
        let neutral = try part(rects, "neutral")
        expectPixel(
            pixels, column: Int(agent.minX * 2), row: Int(agent.midY * 2),
            contrast ? over(.lineStrong, .accentSoft, scheme) : rgba(.accentSoft, scheme), "the agent's outline"
        )
        expectPixel(
            pixels, column: Int(neutral.minX * 2), row: Int(neutral.midY * 2), over(.line, .surface3, scheme),
            "the neutral tile's outline"
        )
    }

    // MARK: The accent, and the status colors

    /// The accent is an agent's or a bot's: a row of either has it (its badge), and a possible agent's never does.
    @Test(arguments: schemes, contrasts)
    func `a possible agent is never drawn with the accent`(scheme: ColorScheme, contrast: Bool) throws {
        let only = AgentsPage.list(AgentsList(status: "s", possibleAgents: [AgentsSamples.aider]))
        let (pixels, rects) = try render(
            only, scheme: scheme, contrast: contrast, actions: AgentsPreviewContent.everything
        )
        let row = try part(rects, "row.0")
        #expect(!Self.contains(pixels, in: row, rgba(.accent, scheme), tolerance: 6), "no accent in the row")
        #expect(!Self.contains(pixels, in: row, rgba(.accentSoft, scheme), tolerance: 2), "no accent-soft in the row")
        // The same colors are there for an agent: its badge and its tile.
        let (agent, agentRects) = try render(.list(AgentsSamples.list), scheme: scheme, contrast: contrast)
        let agentRow = try part(agentRects, "row.0")
        #expect(Self.contains(agent, in: agentRow, rgba(.accent, scheme), tolerance: 6), "the badge")
        #expect(Self.contains(agent, in: agentRow, rgba(.accentSoft, scheme), tolerance: 2), "the tile")
    }

    /// A calm list uses no status color: three agents at work, the app with an agent inside and the rows of everything
    /// else draw no `notice`, `warn` or `danger`, and no `ok`.
    @Test(arguments: schemes, contrasts)
    func `a calm list uses no status color`(scheme: ColorScheme, contrast: Bool) throws {
        let calm = AgentsList(
            status: AgentsSamples.status,
            agents: [AgentsSamples.claudeCode, AgentsSamples.storefront, AgentsSamples.codex],
            marked: AgentsSamples.marked,
            others: [AgentsSamples.apps, AgentsSamples.system]
        )
        let (pixels, rects) = try render(.list(calm), scheme: scheme, contrast: contrast, open: [.apps])
        let content = try part(rects, "content")
        for token in [ColorToken.notice, .warn, .danger, .ok] {
            #expect(!Self.contains(pixels, in: content, rgba(token, scheme)), "\(token)")
        }
    }

    /// The only colors in the full sample are the notice of a possible agent and the warning of an exposure, each with
    /// its glyph and its words.
    @Test(arguments: schemes, contrasts)
    func `the chip is notice and the exposure's triangle is warn, each with its words`(
        scheme: ColorScheme,
        contrast: Bool
    ) throws {
        let (pixels, rects) = try render(.list(AgentsSamples.list), scheme: scheme, contrast: contrast)
        let chip = try part(rects, "row.3.chip")
        expectFill(pixels, at: CGPoint(x: chip.maxX - 3, y: chip.midY), rgba(.noticeSoft, scheme), "the chip's fill")
        let background = rgba(.noticeSoft, scheme)
        let inked = mostInked(pixels, in: chip.insetBy(dx: 8, dy: 4), background: background)
        expectPixel(pixels, column: inked.column, row: inked.row, rgba(.notice, scheme), "the chip's glyph and word")
        if contrast {
            expectPixel(
                pixels, column: Int(chip.minX * 2), row: Int(chip.midY * 2), over(.line, .noticeSoft, scheme),
                "the chip's outline with Increase Contrast"
            )
        } else {
            expectPixel(pixels, column: Int(chip.minX * 2) + 2, row: Int(chip.midY * 2), background, "no outline")
        }
        let glyph = try part(rects, "exposure.glyph")
        expectFill(pixels, at: CGPoint(x: glyph.midX, y: glyph.midY + 1.5), rgba(.warn, scheme), "the triangle")
        let words = try part(rects, "row.4.middle.1")
        let text = CGRect(x: glyph.maxX + 2, y: words.minY, width: words.maxX - glyph.maxX - 2, height: words.height)
        let ink = mostInked(pixels, in: text, background: rgba(.surface1, scheme))
        expectPixel(pixels, column: ink.column, row: ink.row, rgba(.ink, scheme), "the exposure's words are ink")
    }

    // MARK: Text

    @Test(arguments: schemes)
    func `each line is set in its ink`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(.list(AgentsSamples.list), scheme: scheme)
        let card = rgba(.surface1, scheme)
        let expected: [(String, ColorToken)] = [
            ("row.0.name", .ink), ("row.0.state", .ink2), ("row.0.middle.0", .ink), ("row.0.middle.1", .ink2),
            ("row.3.state", .ink2), ("row.4.middle.0", .ink), ("row.4.state", .ink2), ("others.0.title", .ink),
            ("others.0.summary", .ink2),
        ]
        for (name, token) in expected {
            let rect = try part(rects, name)
            let inked = mostInked(pixels, in: rect, background: name.hasPrefix("others") ? card : card)
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(token, scheme), name)
        }
        let status = try part(rects, "status")
        let inked = mostInked(pixels, in: status, background: rgba(.surface0, scheme))
        expectPixel(pixels, column: inked.column, row: inked.row, rgba(.ink, scheme), "the status line")
        let label = try part(rects, "label.0")
        let labelInk = mostInked(pixels, in: label.insetBy(dx: 16, dy: 12), background: card)
        expectPixel(pixels, column: labelInk.column, row: labelInk.row, rgba(.ink3, scheme), "the group's label")
        let footnote = try render(.list(AgentsSamples.veryLittle), scheme: scheme)
        let note = try part(footnote.rects, "footnote")
        let noteInk = mostInked(footnote.pixels, in: note, background: rgba(.surface0, scheme))
        expectPixel(footnote.pixels, column: noteInk.column, row: noteInk.row, rgba(.ink3, scheme), "the closing line")
    }

    /// The sparkline is an agent's or a bot's own, in the accent.
    @Test(arguments: schemes)
    func `a sparkline is drawn in the accent`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(
            .list(AgentsSamples.listWithScopes), scheme: scheme, actions: AgentsPreviewContent.everything
        )
        let sparkline = try part(rects, "row.0.sparkline")
        #expect(Self.contains(pixels, in: sparkline.insetBy(dx: -1, dy: -2), rgba(.accent, scheme), tolerance: 2))
        let none = try render(.list(AgentsSamples.list), scheme: scheme)
        #expect(none.rects["row.0.sparkline"] == nil)
    }

    // MARK: The disclosure rows

    @Test(arguments: schemes)
    func `macOS has its gear on surface-3, and the Apps row no icons`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(.list(AgentsSamples.list), scheme: scheme)
        let tile = try part(rects, "others.1.tile")
        expectFill(pixels, at: CGPoint(x: tile.minX + 3, y: tile.minY + 3), rgba(.surface3, scheme), "macOS's tile")
        let apps = try part(rects, "others.0")
        let summary = try part(rects, "others.0.summary")
        // Right of the summary, where the frame stacks five icons, nothing is drawn.
        let beside = CGPoint(x: apps.maxX - 30, y: apps.midY)
        expectFill(pixels, at: beside, rgba(.surface1, scheme), "no icon stack on the Apps row")
        #expect(summary.maxX < apps.maxX)
        let chevron = try part(rects, "others.0.chevron")
        let inked = mostInked(pixels, in: chevron, background: rgba(.surface1, scheme))
        expectPixel(pixels, column: inked.column, row: inked.row, rgba(.ink3, scheme), "the chevron")
    }

    // MARK: Entries

    @Test(arguments: schemes)
    func `an open row's entries have the neutral tile and ink-2 detail`(scheme: ColorScheme) throws {
        let (pixels, rects) = try render(.list(AgentsSamples.list), scheme: scheme, open: [.apps])
        let entry = try part(rects, "others.0.entry.1")
        let tile = CGRect(x: entry.minX + 36, y: entry.midY - 10, width: 20, height: 20)
        expectFill(pixels, at: CGPoint(x: tile.minX + 3, y: tile.minY + 3), rgba(.surface3, scheme), "an entry's tile")
        let detail = try part(rects, "others.0.entry.1.detail")
        let inked = mostInked(pixels, in: detail, background: rgba(.surface1, scheme))
        expectPixel(pixels, column: inked.column, row: inked.row, rgba(.ink2, scheme), "an entry's detail")
        let note = try part(rects, "others.0.note")
        let noteInk = mostInked(pixels, in: note, background: rgba(.surface1, scheme))
        expectPixel(pixels, column: noteInk.column, row: noteInk.row, rgba(.ink3, scheme), "the browsers' line")
    }
}
