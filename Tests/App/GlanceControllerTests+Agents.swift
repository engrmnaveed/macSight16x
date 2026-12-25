// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightCore
import SightDemo
import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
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

    // MARK: - What is drawn

    /// Glance's height goes by what it draws, so agents that are read and not handed to the view show here.
    @Test func `the agents stand under the strip, and one that is open under its row`() async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        let list = try await glance.readAgents()
        #expect(list.heading == .activeNow)
        #expect(list.rows.map(\.name.spoken) == ["Claude Code", "Cursor", "OpenClaw", "Codex"])
        let closed = try glance.height
        #expect(try closed > glance.heightWithoutAgents)
        try await glance.press(#require(list.rows.first))
        #expect(try glance.height > closed)
    }

    // MARK: - What a press reaches

    @Test func `a press on an agent's row opens it, and a second one closes it`() async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        let row = try #require(try await glance.readAgents().rows.first)
        #expect(glance.openRow == nil)
        try await glance.press(row)
        #expect(glance.openRow == row.id)
        try await glance.press(row)
        #expect(glance.openRow == nil)
    }

    // MARK: - The hold prompt

    /// In the turn the prompt's window comes, and in the turn it goes: nothing here waits between the two.
    @Test func `the header says that one thing needs the person while the hold prompt stands`() async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        _ = try await glance.readAgents()
        #expect(glance.feed.model?.status.sentence == "All quiet.")
        glance.controller.holdPromptStands(at: CGRect(x: 0, y: 0, width: 400, height: 200))
        #expect(glance.feed.model?.status.sentence == Self.held)
        glance.controller.holdPromptStands(at: nil)
        #expect(glance.feed.model?.status.sentence == "All quiet.")
    }

    @Test func `opened beside the hold prompt, Glance says so from the start`() async throws {
        let glance = GlanceOnTheSampleDay()
        glance.controller.holdPromptStands(at: CGRect(x: 0, y: 0, width: 400, height: 200))
        try await glance.open()
        #expect(glance.feed.model?.status.sentence == Self.held)
        _ = try await glance.readAgents()
        #expect(glance.feed.model?.status.sentence == Self.held)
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

    /// Nothing reads connections there yet, so nothing may ask for a read: not the opening, and no press.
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
    }
}
