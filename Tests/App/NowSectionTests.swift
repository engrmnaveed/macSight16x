// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
@testable import SightUI
import SightVitals
import Testing

/// The Now section through the app's own controller and the app's own feeds (docs/engineering/views.md §16.6): what a
/// window's page is given to draw, when it reads, that the hold prompt reaches it, where its controls lead, and what
/// live mode shows. What the feed makes of a day, and how the page is drawn, have tests of their own in their packages.
@Suite(.serialized, .timeLimit(.minutes(5)))
@MainActor
struct NowSectionTests {
    /// What the status says while the hold prompt stands.
    private static let held = "One thing needs you now."

    // MARK: - What is drawn

    /// The view hands on what the feed has and both controls: drawn with less, a part would be missing or elsewhere.
    @Test func `on the sample day the window's page is the feed's, over its vitals`() async throws {
        let now = NowInTheWindow()
        let feed = now.open()
        now.shows(.now)
        let page = try await now.page(of: feed)
        let sample = try #require(now.day)
        let two = sample.reading.sentences.formatter.count(2)
        // 09:40, when the sample day's one connection was held.
        let held = sample.reading.sentences.formatter
            .clockTime(sample.session.scenario.dayStart.addingTimeInterval(9 * 3600 + 40 * 60))
        #expect(page.status == GlanceStatus(
            sentence: "All quiet.", detail: "\(two) agents are working. Nothing new since \(held)."
        ))
        let day = try NowInTheWindow.day(of: page)
        #expect(day.actors.heading == .workingNow)
        #expect(day.actors.rows.map(\.name.spoken) == ["Claude Code", "Claude Code", "OpenClaw"])
        #expect(day.lines?.heading == .sinceYouLooked)
        let drawn = NowInTheWindow.drawn(now.section(feed))
        for part in ["status.sentence", "row.2", "entry.4", "lines.link", "tile.0.value", "tile.3.value"] {
            #expect(drawn[part] != nil, "\(part)")
        }
        #expect(drawn == NowInTheWindow.drawn(NowSectionView(
            page: page,
            tiles: feed.vitals.tiles,
            window: feed.vitals.window,
            actions: NowActions(openActivity: {}, openAgents: {})
        )))
    }

    /// Such a day tells that an agent runs, and neither that it works nor that all is quiet. The heading over what
    /// loads says so before anything was read.
    @Test func `a day that was only looked at says who runs, and nothing of what they do`() async throws {
        let now = NowInTheWindow(on: GlanceOnTheSampleDay(seenBy: .sampler))
        let feed = now.open()
        #expect(feed.page.content == .loading(.runningNow))
        now.shows(.now)
        let page = try await now.page(of: feed)
        let three = try #require(now.day).reading.sentences.formatter.count(3)
        #expect(page.status == GlanceStatus(sentence: "Vitals are live.", detail: "\(three) agents are running."))
        #expect(try NowInTheWindow.day(of: page).actors.heading == .runningNow)
    }

    // MARK: - When it reads

    /// Another section shown, and the window covered: each reaches the feed, and so does the way back.
    @Test(arguments: [(MainSection.system, true), (.activity, true), (.now, false)])
    func `out of sight it claims and reads nothing, and in sight again it does`(
        section: MainSection, isOnScreen: Bool
    ) async throws {
        let now = NowInTheWindow()
        let feed = now.open()
        #expect(feed.turns == nil && now.board.wanted == .background)
        now.shows(.now)
        _ = try await now.page(of: feed)
        let claimed = now.board.wanted
        #expect(claimed.vitals.watched.count == 4 && !claimed.processes)
        now.shows(section, onScreen: isOnScreen)
        #expect(feed.turns == nil && now.board.wanted == .background)
        now.shows(.now)
        #expect(feed.turns != nil && now.board.wanted == claimed)
        now.close()
    }

    // MARK: - From one window to the next

    @Test func `a closed window lets its feed go, and the next has one of its own`() async throws {
        let now = NowInTheWindow()
        let first = now.open()
        now.shows(.now)
        _ = try await now.page(of: first)
        now.close()
        #expect(now.controller.feed == nil && first.turns == nil && now.board.wanted == .background)
        let second = now.open()
        #expect(second !== first && second.reads.started == 0)
        now.shows(.now)
        #expect(try await NowInTheWindow.day(of: now.page(of: second)).lines?.heading == .sinceYouLooked)
        now.close()
    }

    /// With one for each window, "Since you last looked" would forget every look as its window closes.
    @Test func `every window of a run has the run's one last look`() async throws {
        let demo = NowInTheWindow()
        let moment = try #require(demo.day).session.scenario.lastLook
        #expect(demo.feeds.lastLook.moment == moment)
        let live = NowInTheWindow(on: GlanceInLiveMode())
        for now in [demo, live] {
            for _ in 1 ... 2 {
                let feed = now.open()
                #expect(feed.lastLook === now.feeds.lastLook)
                now.shows(.now)
                _ = try await now.page(of: feed)
                now.close()
            }
        }
        // The sample day's stays where it is, and in live mode no line was shown that could have been seen.
        #expect(demo.feeds.lastLook.moment == moment)
        #expect(live.feeds.lastLook.moment == nil)
    }

    // MARK: - The hold prompt

    /// In the turn the prompt's window comes, and in the turn it goes: nothing here waits between the two.
    @Test func `the status says that one thing needs the person while the hold prompt stands`() async throws {
        let now = NowInTheWindow()
        let feed = now.open()
        now.shows(.now)
        let quiet = try await now.page(of: feed).status
        now.controller.holdPromptStands(true)
        #expect(feed.page.status?.sentence == Self.held)
        now.controller.holdPromptStands(false)
        #expect(feed.page.status == quiet && quiet != nil)
        now.close()
    }

    /// The prompt can come while the main window is closed. What is drawn is looked at, before anything was read: while
    /// the page loads, two blocks could stand where the sentence belongs.
    @Test func `a window opened beside the hold prompt has the sentence in its first frame`() {
        let now = NowInTheWindow()
        now.controller.holdPromptStands(true)
        let feed = now.open()
        now.shows(.now)
        #expect(feed.page.status == GlanceStatus(sentence: Self.held, detail: nil))
        #expect(feed.page.content == .loading(.workingNow))
        let drawn = NowInTheWindow.drawn(now.section(feed))
        #expect(drawn["status.sentence"] != nil && drawn["skeleton.status"] == nil)
        now.close()
        now.controller.holdPromptStands(false)
        let next = now.open()
        now.shows(.now)
        #expect(next.page.status == nil)
        now.close()
    }

    /// Demo mode with the hold prompt stands at 09:40:13, before the sample person's last look, so nothing is newer
    /// than that look and the lines are the day's so far.
    @Test func `at the sample day's hold the page is of that moment`() async throws {
        let now = NowInTheWindow(on: GlanceOnTheSampleDay(atTheHold: true))
        now.controller.holdPromptStands(true)
        let feed = now.open()
        now.shows(.now)
        let page = try await now.page(of: feed)
        let formatter = try #require(now.day).reading.sentences.formatter
        #expect(page.status == GlanceStatus(
            sentence: Self.held, detail: "\(formatter.count(3)) agents are working."
        ))
        let lines = try #require(NowInTheWindow.day(of: page).lines)
        #expect(lines.heading == .earlierToday)
        #expect(lines.entries.count { $0.line?.notice == .held } == 1, "what waits for the person is told")
        now.close()
    }

    // MARK: - Where its controls lead

    /// Agents opens on its list. System's page, which another way into the window could have moved, stays.
    @Test func `"See all activity" shows Activity, and the button to Agents its list`() {
        let now = NowInTheWindow()
        let section = now.section(now.open())
        section.actions.openActivity?()
        #expect(now.state.section == .activity)
        now.state.select(.now)
        section.actions.openAgents?()
        #expect(now.state.section == .agents && now.state.agentsRoute == .list)
        #expect(now.state.systemRoute == .overview)
        now.close()
    }

    // MARK: - Live mode

    /// Nothing reads connections there yet, so the app's own maker gives the feed no source: with any, even one that
    /// has nothing to give, the page would load. So nothing asks for a read, and no look at the page asks that
    /// connections be watched, which is what would start a reader. The vitals are read, and the page says what is so.
    @Test func `in live mode the page says that connections aren't visible yet, and reads nothing for it`()
        async throws
    {
        let now = NowInTheWindow(on: GlanceInLiveMode())
        let feed = now.open()
        let unavailable = NowPage(
            status: GlanceStatus(sentence: "Vitals are live.", detail: nil),
            content: .unavailable("Connections aren't visible yet.")
        )
        #expect(feed.page == unavailable)
        now.shows(.now)
        #expect(try await now.page(of: feed) == unavailable)
        #expect(feed.reads.started == 0 && feed.reads.reading == nil)
        #expect(now.board.wanted.vitals != .background && !now.board.wantsConnections)
        let drawn = NowInTheWindow.drawn(now.section(feed))
        #expect(drawn["card"] != nil && drawn["tile.3"] != nil)
        for part in ["actors.heading", "lines.heading", "lines.link", "row.0", "entry.0"] {
            #expect(drawn[part] == nil, "\(part)")
        }
        now.close()
    }
}
