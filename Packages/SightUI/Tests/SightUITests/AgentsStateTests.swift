// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// F3's six states, drawn (views.md §14.4): Loading as skeleton rows at their final size, Empty, Unavailable with
/// the words the page gives, Very little as the list with its closing line, Very much as compact rows in groups,
/// bounded and lazy, and Offline as a banner above the rest. The numbers are F3's: the `.crop`'s inset 20 (the
/// content's insets here), `gap: 12px` between the field and the card in Very much, `.ghead` and `.crow` at 28,
/// `padding: 20px` in the Unavailable card, and the skeleton blocks' sizes.
@MainActor
struct AgentsStateTests {
    private func rects(
        _ page: AgentsPage?,
        size: CGSize = AgentsPreviewContent.first,
        actions: AgentsActions = .none,
        closed: Set<String> = [],
        showsAll: Bool = false
    ) -> [String: CGRect] {
        WindowCheck.rects(of: AgentsPreviewContent.content(
            page, size: size, actions: actions, closed: closed, showsAll: showsAll
        ))
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    // MARK: Staying current

    /// The lengths of time are whole minutes, so the list asks for a newer page at least once a minute while it is
    /// given a way to (`SystemRefresh`, which its own test holds to its interval and its end).
    @Test func `the list asks for a newer page at least once a minute`() {
        #expect(AgentsSectionView.refreshInterval <= .seconds(60))
        #expect(AgentsSectionView.refreshInterval > .zero)
    }

    // MARK: Loading

    @Test func `loading draws four skeleton rows at the final row height, with no spinner`() throws {
        let rects = rects(nil)
        // The status line's block is 300 × 14 in the 20 of a heading's line (F3: `margin: 3px 0`).
        expectRect(rects, "skeleton.status", left: 24, top: 23, width: 300, height: 14)
        let card = try part(rects, "card")
        expectRect(rects, "card", left: 24, top: 56, width: 924)
        for place in 0 ..< 4 {
            expectRect(rects, "skeleton.\(place)", left: card.minX, width: card.width, height: 44)
            #expect(rects["skeleton.\(place).pause"] == nil, "no block where there is no Pause")
        }
        #expect(rects["row.0"] == nil && rects["status"] == nil, "nothing real is drawn before the first page")
        let withPause = self.rects(nil, actions: AgentsPreviewContent.everything)
        expectRect(withPause, "skeleton.0.pause", width: 64, height: 28)
        expectRect(withPause, "skeleton.0", height: 44)
    }

    // MARK: Empty

    @Test func `empty is its two sentences, centred, and no control`() throws {
        let rects = rects(.list(AgentsList(status: "")))
        let empty = try part(rects, "empty")
        let content = try part(rects, "content")
        #expect(abs(empty.midX - content.midX) <= 1 && abs(empty.midY - content.midY) <= 1)
        #expect(rects["card"] == nil && rects["status"] == nil && rects["offline"] == nil)
        let offline = self.rects(.list(AgentsList(status: "", isOffline: true)))
        expectRect(offline, "offline", left: 24, top: 20, width: 924, height: 36)
        #expect(offline["empty"] != nil)
    }

    // MARK: Unavailable

    @Test func `unavailable is one card at the top with the page's words, and a button only if it can`() throws {
        let words = AgentsSamples.unavailableFramed
        let rects = rects(.unavailable(words))
        expectRect(rects, "unavailable", left: 24, top: 20, width: 924)
        let card = try part(rects, "unavailable")
        let title = try part(rects, "unavailable.title")
        // 20 inside the card, then the dashed circle of 16 pt (its symbol is a little wider) and 8 after it.
        #expect(title.minX >= card.minX + 20 + 16 + 8 - 0.5 && title.minX <= card.minX + 20 + 16 + 8 + 5)
        #expect(abs(title.minY - (card.minY + 20)) <= 3)
        let detail = try part(rects, "unavailable.detail")
        #expect(detail.width <= 440.5, "the sentence is at most 440 wide")
        #expect(abs(detail.minX - (card.minX + 20)) <= 0.5)
        #expect(detail.minY >= title.maxY, "under the title")
        #expect(rects["unavailable.turnOn"] == nil)
        let note = try part(rects, "unavailable.note")
        #expect(abs(note.minY - (card.maxY + 12)) <= 0.5)
        let button = self.rects(.unavailable(words), actions: AgentsActions(turnOn: {}))
        let turnOn = try part(button, "unavailable.turnOn")
        #expect(turnOn.height == 28 && turnOn.minY >= (button["unavailable.detail"]?.maxY ?? .infinity))
    }

    @Test func `unavailable with only a title is a heading in a card, and nothing else`() {
        let rects = rects(.unavailable(AgentsSamples.unavailable))
        #expect(rects["unavailable"] != nil && rects["unavailable.title"] != nil)
        #expect(rects["unavailable.detail"] == nil && rects["unavailable.note"] == nil)
        #expect(rects["row.0"] == nil && rects["status"] == nil)
    }

    // MARK: Very much

    @Test func `very much is the filter and its count, then groups of compact rows`() throws {
        let rects = rects(.crowd(AgentsSamples.crowd))
        expectRect(rects, "filter", left: 24, top: 20, height: 28)
        let filter = try part(rects, "filter")
        let count = try part(rects, "count")
        #expect(abs(count.minX - (filter.maxX + 12)) <= 0.5, "the count follows the field 12 after it")
        expectRect(rects, "card", left: 24, top: filter.maxY + 12, width: 924)
        let card = try part(rects, "card")
        expectRect(rects, "group.0", left: card.minX, top: card.minY, width: card.width, height: 28)
        let header = try part(rects, "group.0")
        expectRect(rects, "crow.0.line", top: header.maxY, height: 1)
        expectRect(rects, "crow.0", left: card.minX, top: header.maxY + 1, width: card.width, height: 28)
        let row = try part(rects, "crow.0")
        expectRect(rects, "crow.0.tile", left: row.minX + 12, width: 20, height: 20)
        let tile = try part(rects, "crow.0.tile")
        #expect(abs(tile.midY - row.midY) <= 0.5)
        // The Idle group starts after the sixth row, with a hairline above its header.
        let sixth = try part(rects, "crow.5")
        expectRect(rects, "group.1", top: sixth.maxY + 1, height: 28)
        #expect(rects["crow.6"] != nil && rects["crow.27"] != nil && rects["crow.28"] == nil, "28 rows")
        #expect(rects["filter.clear"] == nil, "no clear button without a way to clear")
        #expect(rects["showAll"] == nil)
    }

    @Test func `a compact row's columns are F3's and nothing is cut`() throws {
        let rects = rects(.crowd(AgentsSamples.crowd))
        let row = try part(rects, "crow.0")
        let columns = AgentsLayout.crowdColumns(width: row.width - 12 - 20)
        expectRect(rects, "crow.0.name", left: row.minX + 12 + 20 + 12, width: columns[1])
        let name = try part(rects, "crow.0.name")
        expectRect(rects, "crow.0.state", left: name.maxX + 12, width: columns[2])
        let state = try part(rects, "crow.0.state")
        expectRect(rects, "crow.0.sent", left: state.maxX + 12, width: 84, right: row.maxX - 20)
        let widths = AgentsGeometryTests.ideal([
            ("Working for 50 min", .caption), ("sent 3.4 MB", .caption), ("Idle 14 min", .caption),
        ])
        #expect(state.width >= widths[0] - 0.5)
        let sent = try part(rects, "crow.0.sent")
        #expect(sent.width >= widths[1] - 0.5)
        let project = try part(rects, "crow.0.project")
        let nameText = try part(rects, "crow.0.nameText")
        #expect(project.minX >= nameText.maxX, "the project follows the name")
    }

    @Test func `with a way to clear the filter the field has its button`() throws {
        let rects = rects(.crowd(AgentsSamples.crowd), actions: AgentsActions(clearFilter: {}))
        let filter = try part(rects, "filter")
        let clear = try part(rects, "filter.clear")
        #expect(clear.width == 20 && clear.height == 20)
        #expect(abs(clear.maxX - (filter.maxX - 8)) <= 0.5)
        #expect(abs(clear.midY - filter.midY) <= 0.5)
        let unfiltered = AgentsSamples.crowd(working: 2, idle: 2)
        let noFilter = self.rects(.crowd(unfiltered), actions: AgentsActions(clearFilter: {}))
        #expect(noFilter["filter"] == nil && noFilter["filter.clear"] == nil && noFilter["count"] != nil)
    }

    /// A filter that keeps nothing is not Empty: the field, its clear button and its count stay, and one line says
    /// that nothing matches (the lead's ruling G1 on the review).
    @Test func `a filter that keeps nothing keeps its field and its count and says nothing matches`() throws {
        let page = AgentsPage.crowd(AgentsCrowd(filter: "zzz", count: "0 of 46 agents and bots", groups: []))
        let rects = rects(page, actions: AgentsActions(clearFilter: {}))
        #expect(rects["empty"] == nil, "not the Empty state")
        expectRect(rects, "filter", left: 24, top: 20, height: 28)
        let filter = try part(rects, "filter")
        let count = try part(rects, "count")
        #expect(abs(count.minX - (filter.maxX + 12)) <= 0.5)
        #expect(rects["filter.clear"] != nil, "the clear button stays")
        #expect(rects["card"] == nil, "no card with no group")
        let none = try part(rects, "noMatch")
        #expect(abs(none.minY - (filter.maxY + 12)) <= 0.5 && none.minX == 24)
        // With no filter in force and no group, the page is Empty, as before.
        let empty = self.rects(.crowd(AgentsCrowd(count: "0", groups: [])))
        #expect(empty["empty"] != nil && empty["noMatch"] == nil)
    }

    /// Very much is bounded: 400 rows draw 50 and "Show all 400", never 400; "Show all" draws the rest.
    @Test func `very much draws the first fifty rows and Show all`() throws {
        let crowd = AgentsSamples.crowd(working: 150, idle: 250)
        let rects = rects(.crowd(crowd), size: CGSize(width: 972, height: 20000))
        #expect(rects["crow.49"] != nil && rects["crow.50"] == nil, "fifty rows")
        let all = try part(rects, "showAll")
        #expect(all.height == 28)
        expectRect(rects, "showAll", left: 24)
        #expect(rects["group.1"] == nil || rects["crow.150"] == nil, "the second group's rows wait for Show all")
        let everything = self.rects(.crowd(AgentsSamples.crowd(working: 60, idle: 60)), showsAll: true)
        #expect(everything["crow.119"] != nil)
        #expect(everything["showAll"] == nil, "nothing is left to show")
    }

    @Test func `a closed group draws its header and no row, and takes no room from the bound`() throws {
        let crowd = AgentsSamples.crowd(working: 60, idle: 10)
        let rects = rects(.crowd(crowd), size: CGSize(width: 972, height: 4000), closed: ["Working"])
        #expect(rects["group.0"] != nil && rects["group.1"] != nil, "both headers")
        // Rows are numbered as drawn: the ten of the second group are the only ones.
        #expect(rects["crow.9"] != nil && rects["crow.10"] == nil, "the ten rows of the open group")
        let first = try part(rects, "group.0")
        let second = try part(rects, "group.1")
        expectRect(rects, "group.1", top: first.maxY + 1, height: 28)
        #expect(second.maxY > first.maxY)
        #expect(rects["showAll"] == nil)
    }

    // MARK: Offline

    @Test func `offline is one banner above the list, which stays as it is`() {
        let rects = rects(.list(AgentsSamples.offline))
        expectRect(rects, "offline", left: 24, top: 20, width: 924, height: 36)
        expectRect(rects, "status", top: 72)
        #expect(rects["row.0"] != nil && rects["row.2"] != nil)
        let crowd = self.rects(.crowd(AgentsSamples.crowd(working: 3, idle: 3, isOffline: true)))
        expectRect(crowd, "offline", left: 24, top: 20, height: 36)
        expectRect(crowd, "count", top: 20 + 36 + 12)
    }
}
