// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The card of everything else against B6 (views.md §5.1, §14.4): the Apps and macOS disclosure rows (at least
/// `size-row`, 36, where B6 draws 40, in a card with `padding: 4px`), the rows an open Apps row shows in place and
/// their bound, the closing line and the Offline banner, and that B6 is the same at every depth (ruling Q18).
@MainActor
struct AgentsOthersGeometryTests {
    private func rects(
        _ page: AgentsPage?,
        size: CGSize = AgentsPreviewContent.first,
        open: Set<AgentsGroup.Kind> = []
    ) -> [String: CGRect] {
        WindowCheck.rects(of: AgentsPreviewContent.content(page, size: size, open: open))
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    @Test func `the disclosure rows are 36 high in a card with 4 around them`() throws {
        let rects = rects(.list(AgentsSamples.list))
        let card = try part(rects, "others")
        expectRect(rects, "others.0", left: card.minX + 4, width: card.width - 8, height: 36)
        let apps = try part(rects, "others.0")
        expectRect(rects, "others.1", left: apps.minX, top: apps.maxY, height: 36)
        #expect(abs(card.height - (4 + 36 + 36 + 4)) <= 0.5)
        // The Apps row has a chevron and no icons; macOS has its tile and no chevron, and its title lines up.
        #expect(rects["others.0.chevron"] != nil && rects["others.1.chevron"] == nil)
        #expect(rects["others.0.tile"] == nil, "no stack of app icons on the Apps row")
        expectRect(rects, "others.1.tile", width: 20, height: 20)
        let macos = try part(rects, "others.1")
        let tile = try part(rects, "others.1.tile")
        #expect(abs(tile.maxX - (macos.maxX - 12)) <= 0.5)
        let first = try part(rects, "others.0.title")
        let second = try part(rects, "others.1.title")
        #expect(abs(first.minX - second.minX) <= 0.5, "the titles line up")
        #expect(abs(first.minX - (apps.minX + 12 + 12 + 12)) <= 0.5)
        let summary = try part(rects, "others.0.summary")
        let widest = AgentsGeometryTests.ideal([("5 online now · 17 services · sent 5.2 MB", .caption)])[0]
        #expect(summary.width >= widest - 0.5)
    }

    @Test func `an open Apps row shows one-line rows with the neutral tile under it`() throws {
        let closed = rects(.list(AgentsSamples.list))
        #expect(closed["others.0.entry.0"] == nil)
        let rects = rects(.list(AgentsSamples.list), open: [.apps])
        let apps = try part(rects, "others.0")
        let note = try part(rects, "others.0.note")
        #expect(abs(note.minY - apps.maxY) <= 0.5 + 4, "the browsers' line is under the row")
        expectRect(rects, "others.0.entry.0", left: apps.minX, width: apps.width, height: 28)
        let first = try part(rects, "others.0.entry.0")
        let second = try part(rects, "others.0.entry.1")
        #expect(abs(second.minY - first.maxY) <= 0.5)
        let name = try part(rects, "others.0.entry.0.name")
        #expect(abs(name.minX - (first.minX + 36 + 20 + 12)) <= 0.5, "a tile of 20 stands under the title")
        let detail = try part(rects, "others.0.entry.0.detail")
        #expect(abs(detail.maxX - (first.maxX - 12)) <= 0.5)
        #expect(rects["others.0.entry.11"] != nil && rects["others.0.entry.12"] == nil, "twelve apps")
        #expect(rects["others.0.showAll"] == nil, "twelve are fewer than the bound")
        let last = try part(rects, "others.0.entry.11")
        expectRect(rects, "others.1", top: last.maxY)
        #expect(rects["others.1.entry.0"] == nil)
    }

    @Test func `an open row with more entries than the bound shows the first and "Show all"`() throws {
        let entries = (0 ..< 300).map { AgentsSamples.entry(UInt64($0), "App \($0)", "1 service · sent 1 KB") }
        let group = AgentsGroup(kind: .apps, title: "Apps (300)", summary: "s", entries: entries)
        let page = AgentsPage.list(AgentsList(status: "s", agents: [AgentsSamples.claudeCode], others: [group]))
        let rects = rects(page, size: CGSize(width: 972, height: 4000), open: [.apps])
        #expect(rects["others.0.entry.49"] != nil && rects["others.0.entry.50"] == nil)
        let button = try part(rects, "others.0.showAll")
        #expect(button.height == 28)
    }

    @Test func `the closing line sits under the cards, and the offline banner above everything`() throws {
        let rects = rects(.list(AgentsSamples.veryLittle))
        let others = try part(rects, "others")
        let footnote = try part(rects, "footnote")
        #expect(abs(footnote.minY - (others.maxY + 16)) <= 0.5)
        expectRect(rects, "footnote", left: 28)
        let offline = self.rects(.list(AgentsSamples.offline))
        expectRect(offline, "offline", left: 24, top: 20, width: 924, height: 36)
        expectRect(offline, "status", top: 20 + 36 + 16)
    }

    /// B6 is the same at 1×, 4× and 16× (the lead's ruling Q18): the view reads no depth.
    @Test(arguments: Depth.allCases)
    func `the list is the same at every depth`(depth: Depth) throws {
        let page = AgentsPage.list(AgentsSamples.list)
        let atDepth = try WindowCheck.image(
            of: AgentsPreviewContent.content(page).environment(\.sightDepth, depth), scheme: .light
        )
        let reference = try WindowCheck.image(of: AgentsPreviewContent.content(page), scheme: .light)
        #expect(Comparison(reference, atDepth).matches)
    }
}
