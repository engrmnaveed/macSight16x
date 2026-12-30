// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// B6's geometry against its frame (views.md §5.1, §14.4), drawn whole with no height limit, since a region that
/// scrolls draws nothing into an image. The numbers are B6's: `.view`'s insets (20 above, 24 at the sides) and
/// `gap: 16px`, the card, a group's label (`padding: 12px 16px 8px`) and a row (44 where B6 draws 56, decision #6 a;
/// `padding: 0 16px`; the grid `28px 220px minmax(0, 1fr) 200px 64px 72px` with a 16 px gap; a `line` above it). The
/// disclosure rows are `AgentsOthersGeometryTests`'.
@MainActor
struct AgentsGeometryTests {
    /// The content area of the first window (1180 × 760) and of the smallest (960 × 600).
    nonisolated static let windows = [CGSize(width: 972, height: 708), CGSize(width: 752, height: 548)]

    private func rects(
        _ page: AgentsPage?,
        size: CGSize = AgentsPreviewContent.first,
        actions: AgentsActions = .none,
        open: Set<AgentsGroup.Kind> = [],
        closed: Set<String> = [],
        showsAll: Bool = false
    ) -> [String: CGRect] {
        WindowCheck.rects(of: AgentsPreviewContent.content(
            page, size: size, actions: actions, open: open, closed: closed, showsAll: showsAll
        ))
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    /// A part of a row, the words it shows and the type they are set in.
    struct Line {
        let part: String
        let text: String
        let style: TypeStyle
    }

    /// The width a text takes on one line, set in a style, from a render of it alone.
    static func ideal(_ samples: [(text: String, style: TypeStyle)]) -> [CGFloat] {
        let view = VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(samples.enumerated()), id: \.offset) { place, sample in
                Text(verbatim: sample.text).sightType(sample.style).fixedSize().frameProbe("ideal.\(place)")
            }
        }
        let rects = WindowCheck.rects(of: view)
        return samples.indices.map { rects["ideal.\($0)"]?.width ?? .infinity }
    }

    // MARK: The page

    /// The agents, the app with an agent inside, and the other apps, in that order (the owner's decision, M2-41).
    @Test func `the status line and the cards sit inside the content's insets, 16 apart`() throws {
        let rects = rects(.list(AgentsSamples.list))
        expectRect(rects, "content", left: 0, top: 0, width: 972, height: 708)
        expectRect(rects, "status", left: 24, top: 20, width: 924, height: 20)
        expectRect(rects, "card", left: 24, top: 56, width: 924)
        let card = try part(rects, "card")
        expectRect(rects, "marked", left: 24, top: card.maxY + 16, width: 924)
        try expectRect(rects, "others", left: 24, top: part(rects, "marked").maxY + 16, width: 924)
        #expect(rects["footnote"] == nil)
        #expect(rects["offline"] == nil)
    }

    @Test func `a group's label is 34 high, a row 44, with a hairline above each`() throws {
        let rects = rects(.list(AgentsSamples.list))
        let card = try part(rects, "card")
        expectRect(rects, "label.0", left: card.minX, top: card.minY, width: card.width, height: 34)
        let label = try part(rects, "label.0")
        #expect(rects["label.0.line"] == nil, "the first label meets the card's top")
        var top = label.maxY
        for place in 0 ..< 4 {
            expectRect(rects, "row.\(place).line", left: card.minX, top: top, width: card.width, height: 1)
            expectRect(rects, "row.\(place)", left: card.minX, top: top + 1, width: card.width, height: 44)
            top += 45
        }
        // The Bots label has a hairline above it, and its row follows.
        expectRect(rects, "label.1.line", top: top, height: 1)
        expectRect(rects, "label.1", top: top + 1, height: 34)
        expectRect(rects, "row.4.line", top: top + 35, height: 1)
        expectRect(rects, "row.4", top: top + 36, height: 44)
        let last = try part(rects, "row.4")
        #expect(abs(card.maxY - last.maxY) <= 0.5, "the card ends with its last row")
    }

    // MARK: A row's cells at the first window

    @Test func `with only words, a row is a tile, a name and a middle cell, with no gap for what is absent`() throws {
        let rects = rects(.list(AgentsSamples.list))
        for place in 0 ..< 3 {
            let row = try part(rects, "row.\(place)")
            expectRect(rects, "row.\(place).tile", left: row.minX + 16, width: 28, height: 28)
            let tile = try part(rects, "row.\(place).tile")
            #expect(abs(tile.midY - row.midY) <= 0.5, "the tile is centred on the row")
            expectRect(rects, "row.\(place).title", left: tile.maxX + 16, width: 220)
            let title = try part(rects, "row.\(place).title")
            expectRect(rects, "row.\(place).middle", left: title.maxX + 16, right: row.maxX - 16)
            for absent in ["scope", "sparkline", "pause"] {
                #expect(rects["row.\(place).\(absent)"] == nil, "\(absent) is not drawn")
            }
        }
        // Two lines, centred on a 44 row: 18 and 14 high.
        let name = try part(rects, "row.0.name")
        let state = try part(rects, "row.0.state")
        let row = try part(rects, "row.0")
        expectRect(rects, "row.0.name", height: 18)
        expectRect(rects, "row.0.state", top: name.maxY, height: 14)
        #expect(abs((name.minY + state.maxY) / 2 - row.midY) <= 0.5)
    }

    @Test func `the project is over its totals, and a bot's totals take the first line over its exposure`() throws {
        let rects = rects(.list(AgentsSamples.list))
        let middle = try part(rects, "row.0.middle")
        expectRect(rects, "row.0.middle.0", left: middle.minX, top: middle.minY, height: 18)
        let project = try part(rects, "row.0.middle.0")
        expectRect(rects, "row.0.middle.1", left: middle.minX, top: project.maxY, height: 14)
        #expect(rects["row.0.middle.2"] == nil)
        // OpenClaw: totals, then the exposure with its triangle in front of its words.
        expectRect(rects, "row.4.middle.0", height: 18)
        let totals = try part(rects, "row.4.middle.0")
        let exposure = try part(rects, "row.4.middle.1")
        #expect(abs(exposure.minY - totals.maxY) <= 0.5)
        let glyph = try part(rects, "exposure.glyph")
        #expect(abs(glyph.minX - exposure.minX) <= 0.5 && glyph.width <= 14, "a triangle of about 10 pt")
    }

    @Test func `with every value and callback, the columns are B6's at the first window`() throws {
        let rects = rects(.list(AgentsSamples.listWithScopes), actions: AgentsPreviewContent.everything)
        for place in [0, 1, 2, 4] {
            let row = try part(rects, "row.\(place)")
            let tile = try part(rects, "row.\(place).tile")
            expectRect(rects, "row.\(place).tile", left: row.minX + 16, width: 28, height: 28)
            expectRect(rects, "row.\(place).title", left: tile.maxX + 16, width: 220)
            let title = try part(rects, "row.\(place).title")
            expectRect(rects, "row.\(place).middle", left: title.maxX + 16, width: 228)
            let middle = try part(rects, "row.\(place).middle")
            expectRect(rects, "row.\(place).scope", left: middle.maxX + 16, width: 200)
            let scope = try part(rects, "row.\(place).scope")
            expectRect(rects, "row.\(place).sparkline", left: scope.maxX + 16, width: 64, height: 16)
            let sparkline = try part(rects, "row.\(place).sparkline")
            let pause = try part(rects, "row.\(place).pause")
            #expect(abs(pause.maxX - (row.maxX - 16)) <= 0.5, "Pause is at the row's trailing edge")
            #expect(pause.minX >= sparkline.maxX + 16 - 0.5 && pause.width <= 72 && pause.height == 28)
            #expect(abs(pause.midY - row.midY) <= 0.5 && abs(sparkline.midY - row.midY) <= 0.5)
            expectRect(rects, "row.\(place)", height: 44)
        }
    }

    /// At the smallest window the card is 704 wide. Without the scope and the sparkline the cells keep all their room;
    /// Pause stays; nothing is drawn in the place of what is gone, and no gap is left.
    @Test func `at the smallest window the scope and the sparkline give way and Pause stays`() throws {
        let rects = rects(
            .list(AgentsSamples.listWithScopes),
            size: AgentsPreviewContent.minimum,
            actions: AgentsPreviewContent.everything
        )
        expectRect(rects, "content", width: 752, height: 548)
        expectRect(rects, "card", left: 24, width: 704)
        for place in [0, 1, 2, 4] {
            let row = try part(rects, "row.\(place)")
            #expect(rects["row.\(place).scope"] == nil && rects["row.\(place).sparkline"] == nil)
            let title = try part(rects, "row.\(place).title")
            let middle = try part(rects, "row.\(place).middle")
            let pause = try part(rects, "row.\(place).pause")
            expectRect(rects, "row.\(place).title", width: 220)
            #expect(abs(middle.minX - (title.maxX + 16)) <= 0.5)
            #expect(abs(pause.maxX - (row.maxX - 16)) <= 0.5)
            #expect(middle.maxX + 16 <= pause.minX + 72 + 0.5 && middle.width >= AgentsLayout.middleMinimum)
        }
    }

    /// A window just wide enough for the scope and not for the sparkline: the first variant that fits.
    @Test func `between the two, the scope stays without the sparkline`() throws {
        let width = AgentsLayout.minimumCardWidth(AgentsLayout.variants(
            hasScope: true, hasSparkline: true, hasPause: true
        )[1]) + 48 + 208
        let rects = rects(
            .list(AgentsSamples.listWithScopes),
            size: WindowLayout.detailSize(window: CGSize(width: width, height: 760)),
            actions: AgentsPreviewContent.everything
        )
        #expect(rects["row.0.scope"] != nil && rects["row.0.sparkline"] == nil)
        let scope = try part(rects, "row.0.scope")
        #expect(scope.width >= AgentsLayout.scopeMinimum - 0.5)
        let narrower = self.rects(
            .list(AgentsSamples.listWithScopes),
            size: WindowLayout.detailSize(window: CGSize(width: width - 1, height: 760)),
            actions: AgentsPreviewContent.everything
        )
        #expect(narrower["row.0.scope"] == nil)
    }

    // MARK: Nothing clipped, no figure cut

    /// Every state line, totals line, exposure and scope line the sample day has is drawn whole at the first window and
    /// at the smallest, with every column given: a figure is never cut (views.md §2), only a name is, at its end.
    @Test(arguments: windows)
    func `no state, totals or scope line is cut`(size: CGSize) throws {
        let rects = rects(.list(AgentsSamples.listWithScopes), size: size, actions: AgentsPreviewContent.everything)
        let expected = [
            Line(part: "row.0.state", text: "Working for 50 min", style: .caption),
            Line(part: "row.1.state", text: "Working for 1 h 15 min", style: .caption),
            Line(part: "row.2.state", text: "Idle 22 min · active 1 h 35 min today", style: .caption),
            Line(part: "row.4.state", text: "Always on · 19 days", style: .caption),
            Line(part: "row.0.middle.1", text: "14 services, 2 new · sent 3.4 MB", style: .caption),
            Line(part: "row.1.middle.1", text: "6 services · sent 1.1 MB", style: .caption),
            Line(part: "row.2.middle.1", text: "4 services · sent 210 KB", style: .caption),
            Line(part: "row.4.middle.0", text: "9 services · sent 640 KB", style: .body),
            Line(part: "row.3.state", text: "Talks to a model provider and runs other tools.", style: .caption),
        ]
        let widths = Self.ideal(expected.map { ($0.text, $0.style) })
        for (place, line) in expected.enumerated() {
            let drawn = try part(rects, line.part)
            #expect(
                drawn.width >= widths[place] - 0.5,
                "\(line.part) is \(drawn.width) wide, \"\(line.text)\" needs \(widths[place])"
            )
        }
        let exposure = Self.ideal([("Reachable from your network", .caption)])[0]
        let line = try part(rects, "row.4.middle.1")
        #expect(line.width >= exposure + 10 + 4 - 0.5, "the exposure line is drawn whole")
        // The scope's lines, where the scope is drawn.
        if size == Self.windows[0] {
            let scope = Self.ideal([("Assistant bot scope", .body), ("11 services allowed", .caption)])
            #expect(try part(rects, "row.4.scope.name").width >= scope[0] - 0.5)
            #expect(try part(rects, "row.0.scope.line").width >= scope[1] - 0.5)
        }
    }

    /// The narrowest column of each kind is wide enough for the widest of its sample words, with a point to spare.
    @Test func `the least widths hold the widest words of the sample day`() {
        let widths = Self.ideal([
            ("Idle 22 min · active 1 h 35 min today", .caption),
            ("14 services, 2 new · sent 3.4 MB", .caption),
            ("Coding agent scope", .body),
            ("Tell Sight what this is", .control),
            ("Pause", .control),
        ])
        #expect(AgentsLayout.titleMinimum >= widths[0])
        #expect(AgentsLayout.middleMinimum >= widths[1])
        #expect(AgentsLayout.scopeMinimum >= widths[2])
        #expect(AgentsLayout.pauseWidth >= widths[4] + 2 * 12, "Pause and its padding fit its column")
    }

    // MARK: A possible agent's row

    @Test func `a possible agent's row is a tile, a name with its chip, what Sight saw, and a button`() throws {
        let rects = rects(.list(AgentsSamples.list), actions: AgentsActions(classify: { _ in }))
        let row = try part(rects, "row.3")
        expectRect(rects, "row.3", height: 44)
        expectRect(rects, "row.3.tile", left: row.minX + 16, width: 28, height: 28)
        let tile = try part(rects, "row.3.tile")
        let name = try part(rects, "row.3.name")
        let chip = try part(rects, "row.3.chip")
        expectRect(rects, "row.3.chip", height: 20)
        #expect(abs(name.minX - (tile.maxX + 16)) <= 0.5)
        #expect(abs(chip.minX - (name.maxX + 8)) <= 0.5, "the chip follows the name 8 pt after it")
        #expect(abs(chip.midY - name.midY) <= 1)
        let state = try part(rects, "row.3.state")
        #expect(abs(state.minX - name.minX) <= 0.5 && state.minY >= name.maxY - 1)
        let button = try part(rects, "row.3.classify")
        #expect(abs(button.maxX - (row.maxX - 16)) <= 0.5 && button.height == 28)
        #expect(abs(button.midY - row.midY) <= 0.5)
        #expect(state.maxX <= button.minX - 16 + 0.5, "the caption stays clear of the button")
        // None of an agent's cells is drawn.
        for absent in ["middle", "scope", "sparkline", "pause"] {
            #expect(rects["row.3.\(absent)"] == nil, "\(absent)")
        }
    }

    @Test func `no button for a possible agent without a way to answer, and no gap where it was`() throws {
        let rects = rects(.list(AgentsSamples.list))
        #expect(rects["row.3.classify"] == nil)
        let row = try part(rects, "row.3")
        let state = try part(rects, "row.3.state")
        #expect(state.maxX <= row.maxX - 16 + 0.5)
        let full = Self.ideal([("Talks to a model provider and runs other tools.", .caption)])[0]
        #expect(state.width >= full - 0.5)
    }
}
