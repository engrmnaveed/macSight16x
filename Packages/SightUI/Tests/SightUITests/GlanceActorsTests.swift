// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// What Glance is given to draw under its strip (docs/engineering/views.md §16.2): how many rows it keeps, which part
/// can be open, when there is no region, and that none of it is ever printed.
struct GlanceActorsTests {
    private static let samples = GlanceActorsSamples.self
    private static let places = samples.claudeCodePlaces

    private static func rows(_ ids: [UInt64]) -> [GlanceActorRow] {
        ids.map { samples.row($0, .agent, "Agent \($0)", line: samples.plain("Working for 1 min")) }
    }

    // MARK: The rows

    @Test func `at most four rows are kept, in their order`() {
        #expect(GlanceActorList.maximumRows == 4)
        let list = GlanceActorList(rows: Self.rows([9, 3, 7, 1, 5, 2]), more: "2 more agents")
        #expect(list.rows.map(\.id.rawValue) == [9, 3, 7, 1])
        #expect(list.more == "2 more agents")
    }

    /// Two rows of one identity would be drawn as one by SwiftUI, and a press on either would open both.
    @Test func `a row whose identity an earlier one has is left out before the rest are counted`() {
        let list = GlanceActorList(rows: Self.rows([1, 1, 2, 2, 3, 4, 5]))
        #expect(list.rows.map(\.id.rawValue) == [1, 2, 3, 4])
    }

    // MARK: What is open

    @Test func `one part is open, and it says which`() {
        let (rows, online) = (Self.samples.rows, Self.samples.online)
        let list = GlanceActorList(rows: rows, online: online, open: .row(rows[0].id, Self.places))
        #expect(list.places(of: rows[0]) == Self.places)
        #expect(!list.isOnlineOpen)
        for other in rows.dropFirst() {
            #expect(list.places(of: other) == nil)
        }
        let programs = GlanceActorList(rows: rows, online: online, open: .online)
        #expect(programs.isOnlineOpen)
        #expect(rows.allSatisfy { programs.places(of: $0) == nil })
    }

    /// A row that has gone since it was opened, one past the fourth, one that does not open; and the line for what else
    /// is online, gone or naming all it counts.
    @Test func `a part that is not there, or that does not open, is not open`() {
        let gone = GlanceActorList(rows: Self.rows([1, 2]), open: .row(AgentRow.Identity(3), Self.places))
        #expect(gone.open == nil)
        let past = GlanceActorList(rows: Self.rows([1, 2, 3, 4, 5]), open: .row(AgentRow.Identity(5), Self.places))
        #expect(past.open == nil)
        let closed = GlanceActorRow(id: AgentRow.Identity(1), kind: .bot, name: AgentWords(name: "OpenClaw"))
        #expect(GlanceActorList(rows: [closed], open: .row(closed.id, Self.places)).open == nil)
        #expect(GlanceActorList(rows: Self.rows([1]), open: .online).open == nil)
        let macOS = GlanceOnline(line: "macOS is also online.")
        #expect(GlanceActorList(rows: Self.rows([1]), online: macOS, open: .online).open == nil)
    }

    /// A row's button says that it shows what was reached. With nothing to show it would leave an empty gap, or
    /// "Today" over nothing.
    @Test func `a row is not opened to nothing`() {
        let rows = Self.samples.rows
        for places in [GlancePlaces(rows: []), GlancePlaces(rows: [], period: "Today")] {
            #expect(GlanceActorList(rows: rows, open: .row(rows[0].id, places)).open == nil)
        }
        let only = GlancePlaces(rows: [], more: "More in Agents")
        #expect(GlanceActorList(rows: rows, open: .row(rows[0].id, only)).places(of: rows[0]) == only)
    }

    /// Opening a part changes nothing else, and takes the place of the one that was open.
    @Test func `a list opens another part and is otherwise the same`() throws {
        guard case let .listed(list) = Self.samples.withApps else {
            Issue.record("the sample is no list")
            return
        }
        let row = try #require(list.rows.first)
        let opened = list.opening(.online).opening(.row(row.id, Self.places))
        #expect(opened.places(of: row) == Self.places && !opened.isOnlineOpen)
        #expect(opened.opening(nil) == list)
        #expect(opened != list && opened.heading == list.heading && opened.online == list.online)
    }

    /// The pictures are shown to a person as what a day looks like, so none has what the words cannot give: a line for
    /// the rest stands only under the three places that show (`TopPlaces.most`), and a line that opens lists every
    /// program that it counts.
    @Test func `the samples are states that a day can have`() {
        for places in [Self.places, Self.samples.shortPlaces, Self.samples.openClawPlaces, Self.samples.sampledPlaces] {
            #expect(places.more != nil && places.rows.count == 3)
        }
        for actors in [Self.samples.withApps, Self.samples.veryLittle, Self.samples.veryMuch, Self.samples.sampled] {
            guard case let .listed(list) = actors, let online = list.online else {
                Issue.record("a sample with no line for what else is online")
                continue
            }
            let apps = online.line.split(separator: " ").compactMap { Int($0) }.first ?? 0
            #expect(online.programs.count == apps, "\(online.line)")
        }
    }

    // MARK: No region

    @Test @MainActor func `with nothing to show there is no region`() {
        let none = GlanceActorActions()
        #expect(GlanceActorsRegion(.listed(GlanceActorList(rows: [])), actions: none) == nil)
        let shown: [GlanceActors] = [
            .loading(.activeNow), Self.samples.empty, Self.samples.unavailable, Self.samples.atTenOhTwo,
            .listed(GlanceActorList(rows: [], more: "3 more bots")),
            .listed(GlanceActorList(rows: [], online: GlanceOnline(line: "macOS is online."))),
            .listed(GlanceActorList(rows: [], notice: "Sight has read connections only through 08:00.")),
        ]
        for actors in shown {
            #expect(GlanceActorsRegion(actors, actions: none) != nil)
        }
    }

    /// The callbacks themselves are not compared, since they are the panel's, made once. Whether each is there is: with
    /// it a control comes or goes, and a region held to be the same would keep the one that leads nowhere.
    @Test @MainActor func `a region is another when a control comes or goes`() throws {
        func region(toggles: Bool, opens: Bool) throws -> GlanceActorsRegion {
            var actions = GlanceActorActions()
            if toggles {
                actions.toggle = { _ in }
            }
            if opens {
                actions.openAgents = {}
            }
            return try #require(GlanceActorsRegion(Self.samples.veryMuch, actions: actions))
        }
        let whole = try region(toggles: true, opens: true)
        #expect(try whole == region(toggles: true, opens: true))
        #expect(try whole != region(toggles: true, opens: false))
        #expect(try whole != region(toggles: false, opens: true))
        #expect(try region(toggles: false, opens: false) == region(toggles: false, opens: false))
    }

    // MARK: Nothing is printed

    /// Names, projects, hosts and addresses are observed: a value that ends in a log by mistake shows none of them.
    @Test func `printing or dumping a row or a place shows none of its words`() {
        let secret = "Secret"
        let words = AgentWords(name: secret)
        let row = GlanceActorRow(
            id: AgentRow.Identity(12), kind: .agent, name: words, project: words, line: words,
            opens: GlanceActorRow.Disclosure(show: words, hide: words)
        )
        let cell = ActivityCellText(text: secret, names: [], spoken: secret)
        let place = GlancePlaceRow(title: cell, detail: cell, received: "1 KB", sent: "2 KB", spokenAmounts: "1 and 2")
        let program = GlanceOnline.Program(name: words)
        let values: [Any] = [
            row, place, program,
            GlanceActors.listed(GlanceActorList(
                rows: [row], online: GlanceOnline(line: "1 app is also online.", programs: [program]),
                open: .row(row.id, GlancePlaces(rows: [place]))
            )),
        ]
        for value in values {
            var dumped = ""
            dump(value, to: &dumped)
            #expect(!dumped.contains(secret))
            #expect(!String(describing: value).contains(secret))
            #expect(!String(reflecting: value).contains(secret))
        }
        #expect(row.description == AgentRow.Identity(12).description)
        #expect(place.description == "<place>")
    }

    // MARK: The words of the views

    /// The headings and the buttons with no name in them, as the frames have them (A3, F1). The headings but the first
    /// and the last button are proposals.
    @Test func `the views' own words are the frames'`() {
        #expect(GlanceText.activeNow == "Active now")
        #expect(GlanceActorsHeading.allCases.map(\.words) == ["Active now", "Running now", "Active", "Running"])
        #expect(GlanceActorsHeading.allCases.map(\.ofNow) == [.activeNow, .runningNow, .activeNow, .runningNow])
        #expect(GlanceActorsHeading.allCases.allSatisfy { $0.loading == "\($0.ofNow.words), loading" })
        #expect(GlanceText.loadingStatus == "Loading status")
        #expect(GlanceText.openAgents == "Open Agents to see all of them")
        #expect(GlanceText.showOnline == "Show the apps that are online")
        #expect(GlanceText.hideOnline == "Hide the apps that are online")
    }

    /// The line of a name holds the name, a space and the project, each in its own type, and nothing else.
    @Test func `the project follows the name in caption and ink-3`() throws {
        let line = GlanceActorRowView.title(Self.samples.claudeCode)
        #expect(String(line.characters) == "Claude Code acme-api")
        let last = try #require(line.runs.last)
        #expect(String(line[last.range].characters) == "acme-api")
        #expect(last.foregroundColor == SightColor.ink3)
        #expect(last.font == AgentWords.nameFont(.caption))
        #expect(line.runs.first?.foregroundColor == nil)
        #expect(String(GlanceActorRowView.title(Self.samples.openClaw).characters) == "OpenClaw")
    }

    /// A project of plain words has no name's font of its own, and is set in caption all the same.
    @Test func `a project that names nothing is set in caption too`() throws {
        let row = GlanceActorRow(
            id: AgentRow.Identity(1), kind: .agent, name: AgentWords(name: "Cursor"),
            project: AgentWords(plain: "a project whose name can't be shown")
        )
        #expect(try #require(GlanceActorRowView.title(row).runs.last).font == TypeStyle.caption.font)
    }
}
