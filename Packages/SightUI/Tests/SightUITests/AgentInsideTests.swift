// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The mark "Agent inside" where it is drawn (views.md §14.4): the Agents list's group of its own, Glance's list of
/// what else is online, and Network by program. What it looks like as a whole is `AgentInsideReferenceTests`'.
@MainActor
struct AgentInsideTests {
    typealias Samples = AgentInsideSamples

    static func agents(_ list: AgentsList = Samples.list, size: CGSize = AgentsPreviewContent.first) -> some View {
        AgentsPreviewContent.content(.list(list), size: size)
    }

    static var glance: some View {
        GlanceActorsPreviewContent.content(.init(actors: Samples.glance)).frame(width: 348)
    }

    static var network: some View {
        NetworkPreviewContent.programs(Samples.programs, width: 704)
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    // MARK: The words

    @Test func `the mark's words are the guide's`() {
        #expect(AgentInsideText.mark == "Agent inside")
        #expect(AgentInsideText.help == "An agent runs inside this app, or the app has one of its own. An agent Sight "
            + "can tell apart has its own row. Everything else is shown as the app's.")
        #expect(AgentsText.appsWithAgent == "Apps with an agent inside")
    }

    @Test func `the mark is read after the app's name, as part of its row`() {
        #expect(AgentsSpoken.markedApp(Samples.cursorWithAgent).label == "Cursor, Agent inside, Claude Code is running "
            + "in it. Cursor's own agent can't be told apart from the app., At least 2 addresses")
        #expect(Samples.online.programs.map { GlanceSpoken.program($0).label }.suffix(4) == [
            "Cursor, Agent inside", "An editor with a name that is far longer, Agent inside", "Slack", "Mail",
        ])
        let other = GlanceOnline.Program(
            name: AgentsSamples.name("Slack"), detail: "Another account on this Mac", hasAgentInside: true
        )
        #expect(GlanceSpoken.program(other).label == "Slack, Agent inside, Another account on this Mac")
        #expect(NetworkSpoken.program(Samples.programs.rows[1], isOpen: false) == SpokenElement(
            label: "Cursor, Agent inside, Address 4 addresses, 198.51.100.22, 198.51.100.23, 2 more addresses, "
                + "This may include what Cursor's own agent connected to., Last seen Now",
            value: "Collapsed"
        ))
    }

    // MARK: The group in the Agents list

    @Test func `a group is of at least one app, each once`() throws {
        #expect(AgentsMarkedApps([]) == nil)
        let twice = try #require(AgentsMarkedApps([Samples.cursor, Samples.xcode, Samples.cursor]))
        #expect(twice.apps.map(\.id) == [Samples.cursor.id, Samples.xcode.id])
        #expect(!AgentsList(status: "", marked: twice).isEmpty)
    }

    @Test func `it stands between the agents and the rest, and is not there with no such app`() throws {
        let rects = WindowCheck.rects(of: Self.agents())
        let (card, marked, others) = try (part(rects, "card"), part(rects, "marked"), part(rects, "others"))
        #expect(abs(marked.minY - card.maxY - 16) <= 0.5 && abs(others.minY - marked.maxY - 16) <= 0.5)
        #expect(marked.width == card.width && marked.minX == card.minX)
        #expect(rects["marked.1"] != nil && rects["marked.2"] == nil && rects["marked.showAll"] == nil)
        let (label, first) = try (part(rects, "label.2"), part(rects, "label.0"))
        #expect(abs((label.minY - marked.minY) - (first.minY - card.minY)) <= 0.5 && label.minX == first.minX)
        for place in 0 ... 1 {
            let row = try part(rects, "marked.\(place)")
            #expect(row.height >= 44)
            expectRect(rects, "marked.\(place).tile", left: row.minX + 16, width: 28, height: 28)
            let (name, chip) = try (part(rects, "marked.\(place).name"), part(rects, "marked.\(place).chip"))
            #expect(abs(chip.minX - name.maxX - 8) <= 0.5 && abs(chip.midY - name.midY) <= 1 && chip.height == 20)
            #expect(try abs(part(rects, "marked.\(place).detail").maxX - (row.maxX - 16)) <= 0.5)
        }
        #expect(WindowCheck.rects(of: Self.agents(AgentsSamples.veryLittle))["marked"] == nil)
    }

    /// The mark is never what gives way: a name is cut, and the sentences and the figures wrap.
    @Test func `in the smallest window a long name is cut before its mark`() throws {
        // As long as a name may be, in the widest letter there is.
        let wide = Samples.app(20, String(repeating: "W", count: 40), Samples.both, "At least 1 address")
        let apps = try #require(Samples.long).apps + [wide]
        let list = AgentsList(status: "s", marked: AgentsMarkedApps(apps))
        let rects = WindowCheck.rects(of: Self.agents(list, size: AgentsPreviewContent.minimum))
        let short = try part(WindowCheck.rects(of: Self.agents()), "marked.0.chip")
        for place in apps.indices {
            let (row, name) = try (part(rects, "marked.\(place)"), part(rects, "marked.\(place).name"))
            let (chip, detail) = try (part(rects, "marked.\(place).chip"), part(rects, "marked.\(place).detail"))
            #expect(abs(chip.width - short.width) <= 0.5 && abs(chip.minX - name.maxX - 8) <= 0.5)
            #expect(chip.maxX <= detail.minX && detail.width <= 220 && detail.maxX <= row.maxX - 15.5)
        }
        #expect(try part(rects, "marked.0").height > 44, "both sentences take two lines")
    }

    /// The sample day's page is taller than the smallest window. It is cut there, as a scroll view cuts it, and its
    /// rows keep the height of what they say.
    @Test func `a page taller than its window squeezes no row`() throws {
        let rects = WindowCheck.rects(of: Self.agents(AgentsSamples.list, size: AgentsPreviewContent.minimum))
        let (row, inside) = try (part(rects, "marked.0"), part(rects, "marked.0.inside"))
        #expect(inside.maxY <= row.maxY && inside.height > 14, "both of its sentences' lines are in the row")
        #expect(try part(rects, "marked").maxY + 16 <= part(rects, "others").minY + 0.5)
    }

    @Test func `a great many are bounded, and the rest are one press away`() {
        let apps = (0 ..< 60).map { Samples.app($0, "App \($0)", Samples.isRunning, "At least 1 address") }
        let list = AgentsList(status: "s", marked: AgentsMarkedApps(apps, note: "A line."))
        let rects = WindowCheck.rects(of: Self.agents(list, size: CGSize(width: 972, height: 4000)))
        #expect(rects["marked.49"] != nil && rects["marked.50"] == nil && rects["marked.showAll"] != nil)
        #expect(rects["marked.note"] != nil)
    }

    // MARK: Glance and Network

    @Test func `the rows in Glance keep their height, and a long name is cut before its mark`() throws {
        let rects = WindowCheck.rects(of: Self.glance)
        for place in 0 ... 2 {
            let (row, chip) = try (part(rects, "program.\(place)"), part(rects, "program.\(place).chip"))
            #expect(row.height == 28 && chip.maxX <= row.maxX + 0.5)
            #expect(try abs(chip.minX - part(rects, "program.\(place).name").maxX - 8) <= 0.5)
        }
        #expect(rects["program.3.chip"] == nil && rects["program.4.chip"] == nil)
    }

    @Test func `in Network the mark is beside the name, or under it where there is no room`() throws {
        let rects = WindowCheck.rects(of: Self.network)
        let (name, chip) = try (part(rects, "program.1.name"), part(rects, "program.1.chip"))
        #expect(abs(chip.minX - name.maxX - 8) <= 1 && abs(chip.midY - name.midY) <= 1)
        let (long, under) = try (part(rects, "program.2.name"), part(rects, "program.2.chip"))
        #expect(abs(under.minX - long.minX) <= 0.5 && under.minY >= long.maxY)
        #expect(rects["program.0.chip"] == nil && rects["program.4.chip"] == nil)
        // An app that is told by one address has the note under it, as one with several has.
        #expect(rects["program.1.note.0"] != nil && rects["program.2.note.0"] != nil)
        #expect(rects["program.3.note.0"] == nil)
    }

    // MARK: Never by color

    /// The neutral chip, with the spark in the words' own gray: the accent would say that the app is an agent.
    @Test(arguments: [ColorScheme.light, .dark], [false, true])
    func `the mark is gray, with its words, and has an outline with Increase Contrast`(
        scheme: ColorScheme, contrast: Bool
    ) throws {
        let chip = AgentInsideChip().frameProbe("chip").padding(20).background(SightColor.surface1)
        let pixels = try WindowCheck.pixels(of: chip, scheme: scheme, increasedContrast: contrast)
        let rect = try part(WindowCheck.rects(of: chip, scheme: scheme, increasedContrast: contrast), "chip")
        let fill = rgba(.surface2, scheme)
        expectFill(pixels, at: CGPoint(x: rect.minX + 4, y: rect.midY), fill, "the chip")
        for (what, from, width) in [("the spark", rect.minX + 7, 12.0), ("its words", rect.minX + 24, 60)] {
            let inked = mostInked(
                pixels, in: CGRect(x: from, y: rect.minY + 3, width: width, height: 14), background: fill
            )
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(.ink2, scheme), what)
        }
        for accent in [ColorToken.accent, .accentSoft] {
            #expect(!AgentsFillTests.contains(pixels, in: rect, over(accent, .surface2, scheme)))
        }
        let edge = contrast ? over(.line, .surface2, scheme) : fill
        expectPixel(pixels, column: Int(rect.midX * 2), row: Int(rect.minY * 2), edge, "the chip's edge")
    }

    /// An app stays an app: its tile is the neutral one, in every place that draws the mark.
    @Test(arguments: [ColorScheme.light, .dark])
    func `a marked app has an app's tile`(scheme: ColorScheme) throws {
        for (view, tile) in [
            (AnyView(Self.agents()), "marked.0.tile"), (AnyView(Self.glance), "program.0.tile"),
            (AnyView(Self.network), "program.1.mark"),
        ] {
            let rect = try part(WindowCheck.rects(of: view, scheme: scheme), tile)
            let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
            expectFill(pixels, at: CGPoint(x: rect.minX + 2.5, y: rect.midY), rgba(.surface3, scheme), tile)
        }
    }
}

/// The same as VoiceOver gets it, read from the accessibility tree (views.md §5.4).
@Suite(.readsAccessibilityTree) @MainActor
struct AgentInsideElementTests {
    private static func said(_ view: some View, size: CGSize = CGSize(width: 924, height: 1200)) -> [String] {
        AccessibilityTree(view, size: size).elements.map(\.label).filter { !$0.isEmpty }
    }

    /// One element for each app, which has the mark in its words, and none for the mark alone.
    @Test func `each marked app is one element that says the mark`() throws {
        let group = try #require(AgentInsideSamples.list.marked)
        let card = Self.said(AgentsMarkedCard(group: group).environment(\.agentsScrolls, false))
        #expect(card.filter { $0.contains("Agent inside") } == group.apps.map { AgentsSpoken.markedApp($0).label })
        #expect(card.first == "Apps with an agent inside")

        let region = try #require(GlanceActorsRegion(AgentInsideSamples.glance, actions: .init()))
        #expect(Self.said(region).filter { $0.contains("Agent inside") }
            == AgentInsideSamples.online.programs.prefix(3).map { GlanceSpoken.program($0).label })

        let programs = NetworkPreviewContent.programs(AgentInsideSamples.programs, width: 924)
        #expect(Self.said(programs).filter { $0.contains("Agent inside") }
            == AgentInsideSamples.programs.rows[1 ... 3].map { NetworkSpoken.program($0, isOpen: false).label })
    }
}
