// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
@testable import SightUI
import Testing

/// The page values and the pure rules over them (views.md §14.4): what a row keeps by its kind, what a list and a
/// crowded page keep, which of F3's states a page is, how many rows a bounded list draws, and the columns of a row.
struct AgentsPageTests {
    typealias Samples = AgentsSamples

    // MARK: Rows

    @Test func `a possible agent keeps only its name and what Sight saw`() {
        let words = AgentsSamples.plain("x")
        let scope = AgentsSamples.scope("Coding agent scope", "11 services allowed")
        let trend = AgentTrend(heights: [0, 1])
        let row = AgentRow(
            id: AgentRow.Identity(1), kind: .possibleAgent, name: AgentsSamples.name("aider"), state: words,
            project: words, totals: words, unkept: words, sent: words, exposure: words, scope: scope, trend: trend
        )
        #expect(row.state != nil)
        #expect(row.project == nil && row.totals == nil && row.unkept == nil && row.sent == nil)
        #expect(row.exposure == nil && row.scope == nil && row.trend == nil)
        #expect(row.middle.isEmpty)
        let agent = AgentRow(
            id: AgentRow.Identity(2), kind: .agent, name: AgentsSamples.name("Cursor"), project: words, totals: words,
            sent: words, exposure: words, scope: scope, trend: trend
        )
        #expect(agent.project != nil && agent.totals != nil && agent.exposure != nil)
        #expect(agent.scope != nil && agent.trend != nil)
    }

    /// The project takes the first line and the totals the second; with no project the totals take the first; why they
    /// count no places comes right after them, and the exposure is always the last. Whatever a row has is drawn: none
    /// is dropped for another.
    @Test func `the middle cell has the lines the row has, in order`() {
        func lines(project: Bool, totals: Bool, unkept: Bool = false, exposure: Bool) -> [String] {
            let row = AgentRow(
                id: AgentRow.Identity(1), kind: .agent, name: AgentsSamples.name("x"),
                project: project ? AgentsSamples.plain("P") : nil,
                totals: totals ? AgentsSamples.plain("T") : nil,
                unkept: unkept ? AgentsSamples.plain("U") : nil,
                exposure: exposure ? AgentsSamples.plain("E") : nil
            )
            return row.middle.map { line in
                switch line {
                case .project: "project \(line.words.spoken)"
                case .unkept: "unkept \(line.words.spoken)"
                case let .totals(_, isFirst): "totals \(line.words.spoken)\(isFirst ? " first" : "")"
                case .exposure: "exposure \(line.words.spoken)"
                }
            }
        }
        #expect(lines(project: true, totals: true, exposure: false) == ["project P", "totals T"])
        #expect(lines(project: false, totals: true, exposure: false) == ["totals T first"])
        #expect(lines(project: false, totals: true, exposure: true) == ["totals T first", "exposure E"])
        #expect(lines(project: true, totals: true, exposure: true) == ["project P", "totals T", "exposure E"])
        #expect(lines(project: true, totals: false, exposure: false) == ["project P"])
        #expect(lines(project: true, totals: true, unkept: true, exposure: true)
            == ["project P", "totals T", "unkept U", "exposure E"])
        #expect(lines(project: false, totals: true, unkept: true, exposure: false) == ["totals T first", "unkept U"])
        #expect(lines(project: false, totals: false, exposure: false).isEmpty)
    }

    @Test func `a trend needs two known points from 0 to 1`() {
        #expect(AgentTrend(heights: [0.2, 0.8]) != nil)
        #expect(AgentTrend(heights: [0, 1, 0.5]) != nil)
        #expect(AgentTrend(heights: []) == nil)
        #expect(AgentTrend(heights: [0.5]) == nil)
        #expect(AgentTrend(heights: [0.5, .nan]) == nil)
        #expect(AgentTrend(heights: [0.5, .infinity]) == nil)
        #expect(AgentTrend(heights: [0.5, -0.1]) == nil)
        #expect(AgentTrend(heights: [0.5, 1.1]) == nil)
    }

    // MARK: Pages

    @Test func `a list keeps each row in the group of its kind, once`() {
        let agent = Samples.claudeCode
        let bot = Samples.openClaw
        let possible = Samples.aider
        let list = AgentsList(
            status: "s",
            agents: [agent, bot, possible, agent],
            possibleAgents: [possible, agent],
            bots: [bot, bot, agent]
        )
        #expect(list.agents.map(\.id) == [agent.id])
        #expect(list.possibleAgents.map(\.id) == [possible.id])
        #expect(list.bots.map(\.id) == [bot.id])
        #expect(list.rows.map(\.id) == [agent.id, possible.id, bot.id], "agents, then possible agents, then bots")
    }

    @Test func `a row whose identity another row has is left out`() {
        let one = AgentRow(id: AgentRow.Identity(1), kind: .agent, name: AgentsSamples.name("A"))
        let same = AgentRow(id: AgentRow.Identity(1), kind: .bot, name: AgentsSamples.name("B"))
        let list = AgentsList(status: "s", agents: [one], bots: [same])
        #expect(list.agents.count == 1 && list.bots.isEmpty)
        let crowd = AgentsCrowd(count: "2", groups: [
            AgentsCrowd.Group(title: "Working", count: "1 of 1", rows: [one]),
            AgentsCrowd.Group(title: "Idle", count: "1 of 1", rows: [same]),
        ])
        #expect(crowd.groups.map(\.title) == ["Working"], "a group left with no row is not kept")
        #expect(crowd.rowCount == 1)
    }

    @Test func `a list is empty only with no row and no group`() {
        #expect(AgentsList(status: "").isEmpty)
        #expect(!AgentsList(status: "", agents: [Samples.claudeCode]).isEmpty)
        #expect(!AgentsList(status: "", possibleAgents: [Samples.aider]).isEmpty)
        #expect(!AgentsList(status: "", bots: [Samples.openClaw]).isEmpty)
        #expect(!AgentsList(status: "", others: [Samples.system]).isEmpty)
    }

    @Test func `a group opens only with entries, and an entry whose identity is taken is left out`() {
        #expect(!Samples.system.isExpandable)
        #expect(Samples.apps.isExpandable)
        let group = AgentsGroup(kind: .apps, title: "Apps (2)", summary: "s", entries: [
            Samples.entry(1, "Safari", "a"), Samples.entry(1, "Mail", "b"), Samples.entry(2, "Slack", "c"),
        ])
        #expect(group.entries.map(\.id) == [1, 2])
    }

    // MARK: States

    @Test func `each page is one of F3's states`() {
        func state(_ page: AgentsPage?) -> AgentsState {
            AgentsState.of(page)
        }
        #expect(state(nil) == AgentsState(content: .loading, isOffline: false))
        #expect(state(.unavailable(Samples.unavailable)) == AgentsState(content: .unavailable, isOffline: false))
        #expect(state(.list(AgentsList(status: ""))) == AgentsState(content: .empty, isOffline: false))
        #expect(state(.list(Samples.list)) == AgentsState(content: .list, isOffline: false))
        #expect(state(.list(Samples.veryLittle)) == AgentsState(content: .list, isOffline: false))
        #expect(state(.list(Samples.offline)) == AgentsState(content: .list, isOffline: true))
        #expect(state(.crowd(Samples.crowd)) == AgentsState(content: .crowd, isOffline: false))
        #expect(state(.crowd(Samples.crowd(working: 3, idle: 2, isOffline: true)))
            == AgentsState(content: .crowd, isOffline: true))
        #expect(state(.crowd(AgentsCrowd(count: "0", groups: []))) == AgentsState(content: .empty, isOffline: false))
        #expect(state(.list(AgentsList(status: "", isOffline: true))) == AgentsState(content: .empty, isOffline: true))
    }

    @Test func `more than twelve agent and bot rows are the crowded form`() {
        #expect(AgentsPage.crowdedAbove == 12)
        #expect(!AgentsPage.isCrowded(rowCount: 0))
        #expect(!AgentsPage.isCrowded(rowCount: 12))
        #expect(AgentsPage.isCrowded(rowCount: 13))
    }

    // MARK: Bounds

    @Test func `a bounded list draws the first rows and says how many more`() {
        typealias Shown = AgentsBounds.Shown
        #expect(AgentsBounds.shown(counts: [6, 22], showsAll: false) == Shown(counts: [6, 22], hidden: 0))
        #expect(AgentsBounds.shown(counts: [30, 30], showsAll: false) == Shown(counts: [30, 20], hidden: 10))
        #expect(AgentsBounds.shown(counts: [60, 5], showsAll: false) == Shown(counts: [50, 0], hidden: 15))
        #expect(AgentsBounds.shown(counts: [60, 5], showsAll: true) == Shown(counts: [60, 5], hidden: 0))
        #expect(AgentsBounds.shown(counts: [0, 0], showsAll: false).hasMore == false)
        #expect(AgentsBounds.shown(counts: [10000], showsAll: false).counts == [50])
        #expect(AgentsBounds.shown(counts: [10000], showsAll: false).hidden == 9950)
        #expect(AgentsBounds.shown(counts: [3, 3], limit: 4, showsAll: false).counts == [3, 1])
        #expect(AgentsBounds.shown(counts: [-3, 4], limit: 2, showsAll: false) == Shown(counts: [0, 2], hidden: 2))
    }

    // MARK: Columns

    @Test func `the columns at the first window and at the smallest`() {
        // The card's width is the window's less the sidebar (208) and the content's insets (2 × 24); the row's cells
        // are inside the row's padding (2 × 16).
        let first = WindowLayoutNumbers.cells(window: 1180)
        let smallest = WindowLayoutNumbers.cells(window: 960)
        #expect(first == 892 && smallest == 672)
        let all = AgentsLayout.Variant(hasScope: true, hasSparkline: true, hasPause: true)
        let frame = AgentsLayout.columns(width: first, all)
        // B6's grid at the first window: 28, 220, the room left, 200, 64, 72, 16 between.
        #expect(frame == AgentsLayout.Columns(
            tile: 28, title: 220, middle: 228, scope: 200, sparkline: 64, pause: 72
        ))
        #expect(frame.widths.reduce(0, +) + 5 * 16 == first)
        let none = AgentsLayout.Variant(hasScope: false, hasSparkline: false, hasPause: false)
        let bare = AgentsLayout.columns(width: first, none)
        #expect(bare.scope == nil && bare.sparkline == nil && bare.pause == nil)
        #expect(bare.widths.reduce(0, +) + 2 * 16 == first, "no column is missing a gap, and none leaves one")
        #expect(bare.title == 220 && bare.middle == first - 28 - 220 - 32)
        let narrow = AgentsLayout.columns(width: smallest, none)
        #expect(narrow.middle >= AgentsLayout.middleMinimum && narrow.title == 220)
    }

    @Test func `a card gives up its sparkline, then its scope, and keeps Pause`() {
        for hasPause in [true, false] {
            let variants = AgentsLayout.variants(hasScope: true, hasSparkline: true, hasPause: hasPause)
            #expect(variants.map(\.hasSparkline) == [true, false, false])
            #expect(variants.map(\.hasScope) == [true, true, false])
            #expect(variants.allSatisfy { $0.hasPause == hasPause })
            let least = variants.map(AgentsLayout.minimumCardWidth)
            #expect(least == least.sorted(by: >), "each variant needs less room than the one before")
        }
        let all = AgentsLayout.variants(hasScope: true, hasSparkline: true, hasPause: true)
        // At the smallest window the card is 704 wide: without the scope and the sparkline it fits, with them not.
        #expect(AgentsLayout.minimumCardWidth(all[0]) > 704)
        #expect(AgentsLayout.minimumCardWidth(all[1]) > 704)
        #expect(AgentsLayout.minimumCardWidth(all[2]) <= 704)
        // At the first window, with all of them given, the card has every column.
        #expect(AgentsLayout.minimumCardWidth(all[0]) <= 924)
    }

    @Test func `every column of a variant keeps its least, whatever the width`() {
        for hasScope in [true, false] {
            for hasSparkline in [true, false] {
                for hasPause in [true, false] {
                    let variant = AgentsLayout.Variant(
                        hasScope: hasScope, hasSparkline: hasSparkline, hasPause: hasPause
                    )
                    let least = AgentsLayout.minimumWidth(variant)
                    for width in stride(from: least, through: least + 600, by: 7) {
                        let columns = AgentsLayout.columns(width: width, variant)
                        #expect(columns.title >= AgentsLayout.titleMinimum && columns.title <= AgentsLayout.titleWidth)
                        #expect(columns.middle >= AgentsLayout.middleMinimum - 0.001)
                        if let scope = columns.scope {
                            #expect(scope >= AgentsLayout.scopeMinimum && scope <= AgentsLayout.scopeWidth)
                        }
                        let gaps = CGFloat(variant.columnCount - 1) * AgentsLayout.columnGap
                        #expect(abs(columns.widths.reduce(0, +) + gaps - width) < 0.001, "the columns fill the row")
                    }
                }
            }
        }
    }

    @Test func `the compact row's columns fill the row`() {
        for width in [500.0, 700, 924] {
            let columns = AgentsLayout.crowdColumns(width: width)
            #expect(columns[0] == 20 && columns[3] == 84)
            #expect(abs(columns.reduce(0, +) + 3 * 12 - width) < 0.001)
            #expect(abs(columns[1] / columns[2] - 1.3) < 0.001)
        }
    }
}

/// The numbers the window gives a card, from the window's width (`WindowLayout`).
enum WindowLayoutNumbers {
    /// The width a row's cells have in a window: the window less the sidebar, the content's insets and the row's
    /// padding.
    static func cells(window: CGFloat) -> CGFloat {
        WindowLayout.contentWidth(window: window) - 2 * AgentsLayout.rowPadding
    }
}
