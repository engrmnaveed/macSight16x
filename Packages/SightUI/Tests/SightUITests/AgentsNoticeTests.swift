// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// What the review asked of the states (the lead's rulings G1, G3, G4 and G9): the state of each page, the notice that
/// stands as one line under what is listed while the Unavailable card stands in place of the rows only when there is
/// nothing to list, a plain list bounded as the crowded form is, and the groups of the crowded form closed by their
/// titles. The numbers are the frames': the page's `gap: 16px` between the cards and the lines under them.
@MainActor
struct AgentsNoticeTests {
    private func rects(
        _ page: AgentsPage?,
        size: CGSize = AgentsPreviewContent.first,
        closed: Set<String> = []
    ) -> [String: CGRect] {
        WindowCheck.rects(of: AgentsPreviewContent.content(page, size: size, closed: closed))
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    /// How many rows of a kind are laid out: the parts named `row.7` or `crow.7`, not `row.7.name` or `row.7.line`.
    static func count(_ rects: [String: CGRect], prefix: String) -> Int {
        rects.keys.filter { name in
            name.hasPrefix(prefix) && !name.dropFirst(prefix.count).isEmpty
                && name.dropFirst(prefix.count).allSatisfy(\.isNumber)
        }.count
    }

    // MARK: The states

    @Test func `a page that lists rows draws its notice, and a page that lists none does not`() {
        typealias State = AgentsState
        let noticed = State(content: .list, isOffline: false, hasNotice: true)
        #expect(State.of(.list(AgentsSamples.listWithNotice)) == noticed)
        #expect(State.of(.list(AgentsSamples.list)).hasNotice == false)
        let nothing = AgentsList(status: "", notice: AgentsSamples.notice)
        #expect(State.of(.list(nothing)) == State(content: .empty, isOffline: false), "nothing to list: no notice")
        #expect(State.of(.unavailable(AgentsSamples.unavailable)).hasNotice == false)
        let crowd = AgentsSamples.crowd(working: 3, idle: 3, notice: AgentsSamples.notice)
        #expect(State.of(.crowd(crowd)) == State(content: .crowd, isOffline: false, hasNotice: true))
        let filtered = AgentsCrowd(filter: "x", count: "0", groups: [], notice: AgentsSamples.notice)
        #expect(State.of(.crowd(filtered)) == State(content: .noMatch, isOffline: false, hasNotice: true))
        let none = AgentsCrowd(count: "0", groups: [], notice: AgentsSamples.notice)
        #expect(State.of(.crowd(none)) == State(content: .empty, isOffline: false))
    }

    // MARK: The notice

    @Test func `a notice is one line under the cards, above the closing line, and no card`() throws {
        let rects = rects(.list(AgentsSamples.listWithNotice))
        let others = try part(rects, "others")
        // 4 in from the cards, as the closing line is (the frame's `padding: 0 4px`).
        expectRect(rects, "notice", left: 28, top: others.maxY + 16, width: 916)
        let notice = try part(rects, "notice")
        #expect(notice.height <= 16, "one line")
        #expect(rects["unavailable"] == nil, "the Unavailable card is not drawn beside rows")
        #expect(rects["row.0"] != nil)
        let both = AgentsList(status: "s", agents: [AgentsSamples.claudeCode], notice: AgentsSamples.notice)
        let withFootnote = AgentsList(
            status: "s", agents: [AgentsSamples.claudeCode], footnote: "closing", notice: AgentsSamples.notice
        )
        let one = self.rects(.list(both))
        let two = self.rects(.list(withFootnote))
        let card = try part(one, "card")
        expectRect(one, "notice", top: card.maxY + 16)
        let line = try part(two, "notice")
        let closing = try part(two, "footnote")
        #expect(closing.minY >= line.maxY, "the closing line is under the notice")
    }

    @Test func `with nothing to list the Unavailable card stands in place of the rows`() {
        let rects = rects(.unavailable(AgentsSamples.unavailable))
        #expect(rects["unavailable"] != nil && rects["notice"] == nil && rects["row.0"] == nil)
    }

    @Test func `a crowd's notice is one line under its card`() throws {
        let crowd = AgentsSamples.crowd(working: 3, idle: 3, notice: AgentsSamples.notice)
        let rects = rects(.crowd(crowd))
        let card = try part(rects, "card")
        expectRect(rects, "notice", left: 28, top: card.maxY + 12)
        let none = self.rects(.crowd(AgentsCrowd(filter: "zz", count: "0", groups: [], notice: AgentsSamples.notice)))
        let filter = try part(none, "filter")
        let noMatch = try part(none, "noMatch")
        expectRect(none, "notice", top: noMatch.maxY + 12)
        #expect(noMatch.minY > filter.maxY)
    }

    // MARK: A bounded list

    @Test func `a plain list draws the first fifty rows and says how many it did not`() {
        let agents = (0 ..< 500).map { AgentsSamples.row(UInt64($0), .agent, "Agent \($0)", state: "Idle 1 min") }
        let bounded = AgentsList(status: "s", agents: agents).bounded()
        #expect(bounded.agents.count == 50 && bounded.hidden == 450)
        #expect(bounded.agents.map(\.id) == agents.prefix(50).map(\.id), "the first fifty, in order")
        let all = AgentsList(
            status: "s",
            agents: (0 ..< 30).map { AgentsSamples.row(UInt64($0), .agent, "A", state: "x") },
            possibleAgents: (100 ..< 105).map { AgentsSamples.row(UInt64($0), .possibleAgent, "P", state: "x") },
            bots: (200 ..< 240).map { AgentsSamples.row(UInt64($0), .bot, "B", state: "x") }
        ).bounded()
        #expect(all.agents.count == 30 && all.possibleAgents.count == 5 && all.bots.count == 15 && all.hidden == 25)
        #expect(AgentsList(status: "s", agents: Array(agents.prefix(50))).bounded().hidden == 0)
        #expect(AgentsList(status: "s", agents: Array(agents.prefix(51))).bounded().hidden == 1)
    }

    /// Five hundred rows build fifty: the rows laid out are counted, and the rest is one line.
    @Test func `five hundred rows build fifty views and one line for the rest`() throws {
        let agents = (0 ..< 500).map { AgentsSamples.row(UInt64($0), .agent, "Agent \($0)", state: "Idle 1 min") }
        let rects = rects(.list(AgentsList(status: "s", agents: agents)), size: CGSize(width: 972, height: 4000))
        #expect(Self.count(rects, prefix: "row.") == 50)
        #expect(rects["row.49"] != nil && rects["row.50"] == nil)
        let card = try part(rects, "card")
        let rest = try part(rects, "rest")
        #expect(abs(rest.minY - (card.maxY + 16)) <= 0.5)
        expectRect(rects, "rest", left: 28)
        let few = self.rects(.list(AgentsSamples.list))
        #expect(few["rest"] == nil, "a list that fits draws no line for the rest")
        #expect(AgentsText.moreRows("450") == "450 more agents and bots aren't shown.")
    }

    @Test func `a group none of whose rows is drawn has no label`() {
        let agents = (0 ..< 60).map { AgentsSamples.row(UInt64($0), .agent, "Agent \($0)", state: "x") }
        let bots = [AgentsSamples.openClaw]
        let page = AgentsPage.list(AgentsList(status: "s", agents: agents, bots: bots))
        let rects = rects(page, size: CGSize(width: 972, height: 4000))
        #expect(Self.count(rects, prefix: "row.") == 50)
        #expect(rects["label.0"] != nil && rects["label.1"] == nil, "no Bots label over no row")
        #expect(rects["rest"] != nil)
    }

    // MARK: Closed groups

    /// A page that comes again with its groups in another order keeps the same group closed: by its title, not by its
    /// place.
    @Test func `a closed group is closed by its title, whatever its place`() {
        let crowd = AgentsSamples.crowd(working: 3, idle: 4)
        let reversed = AgentsCrowd(count: crowd.count, groups: crowd.groups.reversed())
        let size = CGSize(width: 972, height: 4000)
        let first = rects(.crowd(crowd), size: size, closed: ["Idle"])
        let second = rects(.crowd(reversed), size: size, closed: ["Idle"])
        #expect(Self.count(first, prefix: "crow.") == 3, "the three of Working")
        #expect(Self.count(second, prefix: "crow.") == 3, "the same three, with the groups the other way round")
        #expect(first["group.0"] != nil && first["group.1"] != nil && second["group.1"] != nil)
        let neither = rects(.crowd(crowd), size: size, closed: ["Working", "Idle"])
        #expect(Self.count(neither, prefix: "crow.") == 0)
    }
}
