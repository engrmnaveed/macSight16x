// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// A row of Glance or System opens by a click anywhere in it (docs/engineering/views.md §6.11, §9, §10, §16.2): where a
/// click counts, and that the row's button is still the one control VoiceOver, Voice Control and Switch Control get.
///
/// No click reaches a window that is never shown (§6.11), so what is held is the area that takes one (`RowClick`'s
/// probe, there only with something to do), its lines as code (`GlanceWiringSourceTests`), and what the button does.
@MainActor
struct RowClickTests {
    private static let everything = GlanceActorsPreviewContent.everything

    /// The rows of a view that a click opens, each with the area it takes one in.
    private static func clicks(_ rects: [String: CGRect]) -> [String: CGRect] {
        let ending = ".click"
        return Dictionary(uniqueKeysWithValues: rects.filter { $0.key.hasSuffix(ending) }.map {
            (String($0.key.dropLast(ending.count)), $0.value)
        })
    }

    private static func region(
        _ actors: GlanceActors, actions: GlanceActorActions = everything
    ) throws -> [String: CGRect] {
        try FrameCheck.rects(of: #require(GlanceActorsRegion(actors, actions: actions)))
    }

    /// Each click counts over the whole of its row, and nowhere else.
    private static func expectWholeRows(
        _ rects: [String: CGRect], _ rows: Set<String>, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let clicks = clicks(rects)
        #expect(Set(clicks.keys) == rows, sourceLocation: sourceLocation)
        for (name, area) in clicks {
            #expect(area == rects[name], "\(name)", sourceLocation: sourceLocation)
        }
    }

    // MARK: The agents in Glance

    @Test func `a click counts anywhere in an agent's row and in the lines that open`() throws {
        let four: Set = ["row.0", "row.1", "row.2", "row.3"]
        try Self.expectWholeRows(Self.region(GlanceActorsSamples.withApps), four.union(["online.row"]))
        try Self.expectWholeRows(Self.region(GlanceActorsSamples.atTenOhTwo), four)
        try Self.expectWholeRows(Self.region(GlanceActorsSamples.veryMuch), four.union(["more", "online.row"]))
    }

    /// A place is read and not pressed, and so is a program: a click meant for either must not close the row over it.
    @Test(arguments: ["-open", "-open-short", "-open-bot", "-open-online", "-sampled"])
    func `no click counts on what an open row shows`(state: String) throws {
        let shot = try #require(GlanceActorsPreviewContent.shots["glance-actors\(state)"])
        let rects = try Self.region(#require(shot.actors))
        let shown = rects.filter { name, _ in
            ["place.", "places.", "program."].contains { name.hasPrefix($0) }
        }
        let clicks = Self.clicks(rects)
        #expect(shown.count >= 3 && clicks.count >= 2)
        for (row, area) in clicks {
            for (name, rect) in shown {
                #expect(!area.insetBy(dx: 0.5, dy: 0.5).intersects(rect), "\(name) is under \(row)")
            }
        }
    }

    @Test func `a row with nothing to open takes no click`() throws {
        let closed = GlanceActors.listed(GlanceActorList(
            rows: [GlanceActorRow(id: AgentRow.Identity(1), kind: .agent, name: GlanceActorsSamples.name("Codex"))],
            more: "5 more agents",
            online: GlanceOnline(line: "macOS is also online.")
        ))
        try Self.expectWholeRows(Self.region(closed), ["more"])
        let none = GlanceActorActions()
        for actors in [closed, GlanceActorsSamples.withApps, GlanceActorsSamples.veryMuch] {
            try Self.expectWholeRows(Self.region(actors, actions: none), [])
        }
        for actors in [.loading(.activeNow), GlanceActorsSamples.empty, GlanceActorsSamples.unavailable] {
            try Self.expectWholeRows(Self.region(actors), [])
        }
    }

    // MARK: The top users of a dropdown

    /// "node" and "git" are lone processes, so they open to nothing, and neither does a process under its app.
    @Test func `a click counts anywhere in an app's row, open or closed`() {
        for open in [[], DropdownSamples.cpuOpen] {
            let rects = FrameCheck.rects(of: Self.topUsers(open: .constant(open)))
            Self.expectWholeRows(rects, ["topUsers.row.0", "topUsers.row.2", "topUsers.row.3"])
            #expect(rects["topUsers.row.1"] != nil && rects["topUsers.row.4"] != nil)
        }
        for list in [.unknown(.notReported), .unknown(.notCovered)] as [Observed<ProcessList>] {
            let section = TopUsersSection(list: list, detail: "", whole: nil, open: .constant([]))
            Self.expectWholeRows(FrameCheck.rects(of: section), [])
        }
    }

    static func topUsers(open: Binding<Set<ProcessList.RowID>>) -> TopUsersSection {
        TopUsersSection(
            list: .known(DropdownSamples.cpuUsers), detail: DropdownText.detail(of: .cpu), whole: 0.23, open: open
        )
    }

    // MARK: System's tables

    @Test(arguments: [SystemTableModel.Kind.overview, .cpuDetail(inUse: 0.23)])
    func `only System rows with processes to show take a click across the table`(kind: SystemTableModel.Kind) throws {
        let model = SystemTableModel(.known(SystemSamples.table), formatter: FixedRendering.formatter, kind: kind)
        for open in [[], SystemSamples.tableOpen] {
            let table = SystemTableView(model: model, depth: .inspect, open: .constant(open))
            let rects = WindowCheck.rects(of: table.frame(width: 760))
            Self.expectWholeRows(rects, ["table.row.0", "table.row.1"])
            let width = try #require(rects["table"]).width
            let processes = rects.filter { $0.key.hasPrefix("table.process.") }
            #expect(processes.count == (open.isEmpty ? 0 : 8))
            for area in Self.clicks(rects).values {
                #expect(area.width == width)
                for process in processes.values {
                    #expect(!area.insetBy(dx: 0.5, dy: 0.5).intersects(process))
                }
            }
        }
    }

    // MARK: The line for the rest in the Now page

    /// The card has the same line, and it opens the same page.
    @Test func `a click counts anywhere in the Now page's line for the rest`() {
        let shot = NowPreviewContent.Shot(page: NowSamples.veryMuch)
        Self.expectWholeRows(WindowCheck.rects(of: NowPreviewContent.content(shot)), ["more"])
        Self.expectWholeRows(WindowCheck.rects(of: NowPreviewContent.content(shot, actions: NowActions())), [])
    }
}

/// A row that opens by a click has one element that acts, its button, as before (views.md §3): the click is for the
/// pointer alone, and gives the row's words no press and no action.
@Suite(.readsAccessibilityTree) @MainActor
struct RowClickElementTests {
    /// What was pressed, in order.
    @MainActor
    private final class Pressed {
        var log: [String] = []

        var actions: GlanceActorActions {
            GlanceActorActions(
                toggle: { part in
                    switch part {
                    case let .row(id): self.log.append("row \(id)")
                    case .online: self.log.append("online")
                    }
                },
                openAgents: { self.log.append("agents") }
            )
        }
    }

    @Test(arguments: [("", 5), ("-much", 6), ("-open", 6), ("-open-online", 5)])
    func `only a row's button acts, once for each press`(state: String, buttons: Int) throws {
        let actors = try #require(GlanceActorsPreviewContent.shots["glance-actors\(state)"]?.actors)
        let pressed = Pressed()
        let tree = try AccessibilityTree(#require(GlanceActorsRegion(actors, actions: pressed.actions)))
        #expect(tree.buttons.count == buttons)
        for element in tree.elements where element.role != "AXButton" {
            #expect(!element.press(), "\(element.words) can be pressed")
            #expect(element.actions.isEmpty, "\(element.words) offers \(element.actions)")
        }
        #expect(pressed.log.isEmpty)
        for (place, button) in tree.buttons.enumerated() {
            #expect(button.press(), "\(button.words) cannot be pressed")
            #expect(pressed.log.count == place + 1, "\(button.words)")
        }
        #expect(Set(pressed.log).count == buttons, "\(pressed.log)")
    }

    /// The top users with what is open held, as a dropdown holds it.
    private struct TopUsers: View {
        @State private var open: Set<ProcessList.RowID> = []

        var body: some View {
            RowClickTests.topUsers(open: $open)
        }
    }

    @Test func `an app's button opens its row and closes it, and nothing else in the row acts`() throws {
        let tree = AccessibilityTree(TopUsers(), size: CGSize(width: 348, height: 900))
        let closed = tree.elements.map(\.words)
        let shut = ["Xcode", "Safari", "Slack"].map { "Show the processes behind \($0)" }
        #expect(tree.buttons.map(\.label) == shut)
        for element in tree.elements where element.role != "AXButton" {
            #expect(!element.press(), "\(element.words) can be pressed")
        }
        tree.settle()
        #expect(tree.elements.map(\.words) == closed)

        #expect(try #require(tree.button("Show the processes behind Xcode")).press())
        tree.settle()
        #expect(tree.buttons.map(\.label) == ["Hide the processes behind Xcode"] + shut.dropFirst())
        #expect(tree.elements.contains { $0.label == "SourceKitService" })
        #expect(!tree.elements.contains { $0.label == "SourceKitService" && $0.press() })

        #expect(try #require(tree.button("Hide the processes behind Xcode")).press())
        tree.settle()
        #expect(tree.elements.map(\.words) == closed)
    }
}
