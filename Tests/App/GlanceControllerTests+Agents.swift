// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightCore
import SightDemo
import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import SightVitals
import SwiftUI
import Testing

/// The agents under Glance's strip through the app's own controller and panel (docs/engineering/views.md §16.3): that
/// they are drawn, that a press reaches them, that the hold prompt reaches the header, and what live mode shows. When
/// the day is read and what is said of it have tests of their own in their packages.
///
/// They belong to the suite of the controller, whose tests run one at a time.
extension GlanceControllerTests {
    /// The sentence of the header while the hold prompt stands.
    private static let held = "One thing needs you now."

    /// Where a hold prompt stands.
    private static let prompt = CGRect(x: 0, y: 0, width: 400, height: 200)

    // MARK: - What is drawn

    /// Glance's height goes by what it draws, so agents that are read and not handed to the view show here.
    @Test func `the agents stand under the strip, and one that is open under its row`() async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        let list = try await glance.readAgents()
        #expect(list.heading == .activeNow)
        #expect(list.rows.map(\.name.spoken) == ["Claude Code", "Claude Code", "OpenClaw", "Codex"])
        let closed = try glance.height
        #expect(try closed > glance.heightWithoutAgents)
        try await glance.press(#require(list.rows.first))
        #expect(try glance.height > closed)
    }

    // MARK: - What a press reaches

    /// Each row in turn, so that a press which opened another agent's row would show.
    @Test func `a press on an agent's row opens that one, and a second one closes it`() async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        let rows = try await glance.readAgents().rows
        #expect(rows.count == 4 && glance.openRow == nil)
        for row in rows {
            try await glance.press(row)
            #expect(glance.openRow == row.id)
        }
        try await glance.press(#require(rows.last))
        #expect(glance.openRow == nil)
    }

    /// The demo's clock stands still, so what was read there never gets old: Glance reads as it opens and for a row
    /// that is opened, and at no other time.
    @Test func `back from a dropdown the open row is still open, and the next opening starts afresh`() async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        let row = try #require(try await glance.readAgents().rows.last)
        try await glance.press(row)
        #expect(glance.feed.agents.reads.started == 2)
        try await glance.press(.cpu)
        try glance.actions.onBack()
        await glance.settle()
        #expect(glance.openRow == row.id)
        #expect(glance.feed.agents.reads.started == 2)
        glance.item.onPrimaryClick?()
        try await glance.open(atFirstFrame: {
            #expect(glance.feed.agents.actors == .loading(.activeNow))
        })
        _ = try await glance.readAgents()
        #expect(glance.openRow == nil)
        #expect(glance.feed.agents.reads.started == 3)
    }

    // MARK: - The hold prompt

    /// In the turn the prompt's window comes, and in the turn it goes: nothing here waits between the two.
    @Test func `the header says that one thing needs the person while the hold prompt stands`() async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        _ = try await glance.readAgents()
        #expect(glance.feed.model?.status.sentence == "All quiet.")
        glance.controller.holdPromptStands(at: Self.prompt)
        #expect(glance.feed.model?.status.sentence == Self.held)
        glance.controller.holdPromptStands(at: nil)
        #expect(glance.feed.model?.status.sentence == "All quiet.")
    }

    /// What is drawn and not what the feed has: while the rows load, two blocks could stand where the sentence belongs.
    @Test func `opened beside the hold prompt, Glance has the sentence in its first frame`() async throws {
        let glance = GlanceOnTheSampleDay()
        glance.controller.holdPromptStands(at: Self.prompt)
        var first: [String: CGRect] = [:]
        try await glance.open(atFirstFrame: {
            #expect(glance.feed.agents.actors == .loading(.activeNow))
            first = glance.drawn
        })
        #expect(first["skeleton.status"] == nil && first["skeleton.detail"] == nil)
        #expect(try #require(first["header.sentence"]).size == DrawnGlance.size(ofSentence: Self.held))
        _ = try await glance.readAgents()
        #expect(glance.drawn["header.sentence"] == first["header.sentence"])
    }

    /// With nothing that needs the person the header waits with the rows, and a prompt ends that wait.
    @Test func `a prompt that comes while the agents load puts the sentence in the header at once`() async throws {
        let glance = GlanceOnTheSampleDay()
        var frames: [[String: CGRect]] = []
        try await glance.open(atFirstFrame: {
            frames.append(glance.drawn)
            glance.controller.holdPromptStands(at: Self.prompt)
            frames.append(glance.drawn)
            glance.controller.holdPromptStands(at: nil)
            frames.append(glance.drawn)
        })
        #expect(frames.map { $0["skeleton.status"] != nil } == [true, false, true])
        #expect(frames.map { $0["header.sentence"] != nil } == [false, true, false])
    }

    // MARK: - With a newer version known, and with little room

    /// The line for a newer version comes from the updates and the agents from their feed: each has to be handed on.
    @Test func `the line for a newer version stands between the agents and the footer`() async throws {
        let glance = GlanceOnTheSampleDay()
        glance.controller.onOpenWindow = { _ in }
        glance.controller.updates = try .knowingOfANewerVersion()
        try await glance.open()
        _ = try await glance.readAgents()
        let parts = glance.drawn
        let (agents, update) = try (#require(parts["middle.region"]), #require(parts["update"]))
        #expect(agents.height > 100)
        #expect(update.minY == agents.maxY + 1)
        #expect(try #require(parts["footer"]).minY == update.maxY + 1)
    }

    /// Glance has no place on a screen here, so no display gives it a limit: the test sets the one it hands on.
    @Test func `with little room the agents scroll, and nothing else gives way`() async throws {
        let glance = GlanceOnTheSampleDay()
        glance.controller.onOpenWindow = { _ in }
        glance.controller.updates = try .knowingOfANewerVersion()
        try await glance.open()
        _ = try await glance.readAgents()
        let (whole, height) = try (glance.drawn, glance.height)
        let taken: CGFloat = 100
        try #require(glance.controller.shown).hosting.rootView.heightLimit = height - taken
        #expect(try glance.height == height - taken)
        let parts = glance.drawn
        for name in ["header", "strip"] {
            #expect(parts[name] == whole[name] && parts[name] != nil, "\(name)")
        }
        for name in ["update", "footer"] {
            #expect(parts[name] == whole[name]?.offsetBy(dx: 0, dy: -taken) && parts[name] != nil, "\(name)")
        }
        #expect(try #require(parts["middle.region"]).height == #require(whole["middle.region"]).height - taken)
    }

    // MARK: - Whose day it is

    /// The section has the agents and the bots in two groups, and Glance has both in one order of its own, so the names
    /// are compared and not the order.
    @Test func `the same agents of one day are listed in Glance and in the Agents section`() async throws {
        let glance = GlanceOnTheSampleDay()
        #expect(glance.day.reading.registry != nil)
        #expect(glance.day.reading.sentences.suffixes.refusal == nil)
        try await glance.open()
        let rows = try await glance.readAgents().rows
        let section = glance.agents.makeFeed()
        section.setShown(true)
        await section.settle()
        guard case let .list(list) = section.page else {
            Issue.record("the Agents section has no list")
            return
        }
        #expect(rows.map(\.name.spoken).sorted() == (list.agents + list.bots).map(\.name.spoken).sorted())
        section.close()
    }

    /// Such a day tells that an agent runs, and neither that it works nor that all is quiet.
    @Test func `a day that was only looked at says who runs, and nothing of what they do`() async throws {
        let glance = GlanceOnTheSampleDay(seenBy: .sampler)
        #expect(glance.feed.agents.actors == .loading(.runningNow))
        try await glance.open()
        #expect(try await glance.readAgents().heading == .runningNow)
        let three = glance.day.reading.sentences.formatter.count(3)
        #expect(glance.feed.model?.status == GlanceStatus(
            sentence: "Vitals are live.", detail: "\(three) agents running."
        ))
    }

    // MARK: - Live mode

    /// Nothing reads connections there yet, so nothing may ask for a read: not the opening, and no press. Nor does
    /// Glance ask that connections be watched, which is what would start a reader.
    @Test func `in live mode Glance says that connections aren't visible yet, and reads nothing for it`() async throws {
        let glance = GlanceInLiveMode()
        await glance.open()
        let feed = glance.controller.feed
        let unavailable = GlanceActors.unavailable("Connections aren't visible yet.")
        #expect(feed.model?.status == GlanceStatus(sentence: "Vitals are live.", detail: nil))
        #expect(feed.agents.actors == unavailable)
        let hosting = try #require(glance.controller.shown?.hosting)
        #expect(try GlanceOnTheSampleDay.height(of: hosting) > GlanceOnTheSampleDay.heightWithoutAgents(hosting))
        hosting.rootView.actions.actors.toggle?(.online)
        #expect(feed.agents.actors == unavailable)
        #expect(feed.agents.reads.started == 0)
        #expect(feed.agents.reads.reading == nil)
        #expect(glance.board.wanted.vitals != .background)
        #expect(glance.board.wantsConnections == false)
    }
}
