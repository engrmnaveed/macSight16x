// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// The places that say who runs, as the day begins again at an erase or at midnight, and the Agents list as it is told
/// of new data (views.md §14.5, §16.3, §16.5). The rules that Glance and the Now page share are `ActorsReadsTests`'.
@Suite(.hangCeiling)
@MainActor
struct WhoRunsDayAgainTests {
    typealias Clock = ActivityFeedTests.Clock

    // MARK: The day begins again

    /// In the turn it is told, the list has no page, so nothing of the erased day stands there while it is read.
    @Test func `as the day begins again the list has nothing of the day before`() async throws {
        let (agents, gate) = try (AgentsDay.agents(), Gate())
        let feed = AgentsDay.feed { moment in
            await gate.pass()
            return agents.reading(at: moment)
        }
        feed.setShown(true)
        await gate.waitForArrivals(1)
        await gate.letOneThrough()
        await feed.settle()
        let row = try #require(AgentsDay.list(feed.page).agents.first).id
        #expect(feed.session(of: row) != nil)
        feed.refresh()
        await gate.waitForArrivals(2)
        feed.dayBeganAgain()
        #expect(feed.page == nil && feed.session(of: row) == nil)
        await gate.letOneThrough()
        await gate.waitForArrivals(3)
        #expect(feed.page == nil, "what was read of the day before")
        await gate.letOneThrough()
        await feed.settle()
        #expect(try AgentsDay.list(feed.page).agents.count == 3 && feed.started == 3)
    }

    /// An erase is made in Settings, with the list out of sight.
    @Test func `out of sight the list lets go of the day too, and closed it does nothing`() async throws {
        let agents = try AgentsDay.agents()
        let feed = AgentsDay.feed { agents.reading(at: $0) }
        feed.setShown(true)
        await feed.settle()
        feed.setShown(false)
        #expect(feed.page != nil)
        feed.dayBeganAgain()
        await feed.settle()
        #expect(feed.page == nil && feed.started == 1)
        feed.setShown(true)
        await feed.settle()
        #expect(feed.page != nil && feed.started == 2)
        feed.close()
        feed.dayBeganAgain()
        await feed.settle()
        #expect(feed.started == 2)
    }

    /// Nothing tells a page of midnight that is told of new data alone, so its next read finds out by itself. Whatever
    /// that read gives, the rows of yesterday are gone before it does.
    @Test func `a read on another date begins the day again`() async throws {
        let (agents, gate, now) = try (AgentsDay.agents(), Gate(), AgentsDay.now)
        let clock = Clock(now)
        let feed = AgentsDay.feed(clock: clock, refresh: .whenTold) { _ in
            await gate.pass()
            return agents.reading(at: now)
        }
        feed.setShown(true)
        await gate.waitForArrivals(1)
        await gate.letOneThrough()
        await feed.settle()
        #expect(feed.page != nil)
        clock.set(AgentsDay.at(24, 0, 1))
        feed.dayHasNewData()
        #expect(feed.page == nil)
        await gate.waitForArrivals(2)
        await gate.letOneThrough()
        await feed.settle()
        #expect(feed.page != nil)
    }

    @Test func `so do Glance and the Now page, in sight and out of it`() async throws {
        let glance = try await GlanceActorsFeedTests.shown()
        #expect(glance.status.sentence == "All quiet.")
        glance.dayBeganAgain()
        #expect(glance.actors == .loading(.activeNow) && glance.status.sentence == "Vitals are live.")
        await glance.settle()
        #expect(try GlanceDay.list(glance.actors).rows.count == 4)
        let stage = try NowStage(source: NowStage.source(seenBy: .everything))
        await stage.connect(.connected)
        await stage.show()
        #expect(try !stage.lines().isEmpty)
        stage.feed.dayBeganAgain()
        #expect(stage.feed.page == NowPage(status: nil, content: .loading(.workingNow)))
        await stage.settle()
        #expect(try stage.day().actors.rows.count == 3)
        stage.feed.setShown(false)
        stage.feed.dayBeganAgain()
        #expect(stage.feed.page == NowPage(status: nil, content: .loading(.workingNow)))
        #expect(stage.feed.reads.started == 2)
    }

    // MARK: The list told of new data

    @Test func `told of new data the list reads then, and asks for no minute tick`() async throws {
        let agents = try AgentsDay.agents()
        let feed = AgentsDay.feed(refresh: .whenTold) { agents.reading(at: $0) }
        feed.dayHasNewData()
        #expect(feed.started == 0)
        feed.setShown(true)
        #expect(!feed.isRefreshing, "one clock, and it is not the view's")
        await feed.settle()
        feed.dayHasNewData()
        await feed.settle()
        #expect(feed.started == 2 && feed.waitingForSoon == nil)
        feed.setShown(false)
        feed.dayHasNewData()
        await feed.settle()
        #expect(feed.started == 2)
    }

    /// The first read of a long day can take longer than the time to the next call. If each call dropped the read that
    /// is out, the page would never come.
    @Test func `a read of the list that is out is let finish, and one more follows`() async throws {
        let (agents, gate) = try (AgentsDay.agents(), Gate())
        let feed = AgentsDay.feed(refresh: .whenTold) { moment in
            await gate.pass()
            return agents.reading(at: moment)
        }
        feed.setShown(true)
        await gate.waitForArrivals(1)
        for _ in 0 ..< 3 {
            feed.dayHasNewData()
        }
        await gate.letOneThrough()
        await gate.waitForArrivals(2)
        #expect(feed.finished == 1 && feed.published == 1, "what the first read brought is shown")
        await gate.letOneThrough()
        await feed.settle()
        #expect(feed.started == 2)
    }
}
