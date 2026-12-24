// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
import SightUI
import Synchronization
import Testing

/// When the Agents feed reads and what it publishes (views.md §14.5): only while Agents can be seen, off the main
/// actor, and never a read that something later made stale. `AgentsFeedLimitTests` holds what a source that is slow, or
/// never answers, cannot do. A test waits for things to happen, never for time to pass, and has a limit, so that one
/// waiting for what never comes fails.
@Suite(.hangCeiling)
@MainActor
struct AgentsFeedTests {
    typealias Clock = ActivityFeedTests.Clock

    static func states(_ feed: AgentsFeed) throws -> [String?] {
        try AgentsDay.list(feed.page).agents.map { AgentsDay.drawn($0.state) }
    }

    // MARK: - Reading

    @Test func `nothing is read until Agents can be seen, and then once`() async throws {
        let agents = try AgentsDay.agents()
        let feed = AgentsDay.feed { agents.reading(at: $0) }
        feed.refresh()
        feed.setShown(false)
        await feed.settle()
        #expect(feed.page == nil && feed.started == 0)
        feed.setShown(true)
        feed.setShown(true)
        await feed.settle()
        #expect(feed.started == 1 && feed.published == 1)
        #expect(try AgentsDay.list(feed.page).agents.count == 3)
    }

    /// The minute tick moves the lengths of time on, and every row stays the row it was.
    @Test func `a minute later the times move on and the rows keep their identities`() async throws {
        let agents = try AgentsDay.agents()
        let clock = Clock(AgentsDay.now)
        let feed = AgentsDay.feed(clock: clock) { agents.reading(at: $0) }
        feed.setShown(true)
        await feed.settle()
        let first = try AgentsDay.list(feed.page)
        #expect(try Self.states(feed).first == "Working for 50 min")
        clock.set(AgentsDay.now.addingTimeInterval(60))
        feed.refresh()
        await feed.settle()
        let second = try AgentsDay.list(feed.page)
        #expect(try Self.states(feed).first == "Working for 51 min")
        for rows in [\AgentsList.agents, \.possibleAgents, \.bots] {
            #expect(first[keyPath: rows].map(\.id) == second[keyPath: rows].map(\.id))
        }
        #expect(first.others.map { $0.entries.map(\.id) } == second.others.map { $0.entries.map(\.id) })
        #expect(feed.published == 2)
    }

    @Test func `a page that reads the same is not published again`() async throws {
        let agents = try AgentsDay.agents()
        let feed = AgentsDay.feed { agents.reading(at: $0) }
        feed.setShown(true)
        await feed.settle()
        feed.refresh()
        await feed.settle()
        feed.setShown(false)
        feed.setShown(true)
        await feed.settle()
        #expect(feed.finished == 3 && feed.published == 1)
    }

    @Test func `with the clock set back the page is the earlier moment's`() async throws {
        let agents = try AgentsDay.agents()
        let clock = Clock(AgentsDay.now)
        let feed = AgentsDay.feed(clock: clock) { agents.reading(at: $0) }
        feed.setShown(true)
        await feed.settle()
        clock.set(AgentsDay.at(8, 30))
        feed.refresh()
        await feed.settle()
        #expect(try AgentsDay.list(feed.page).agents.map { AgentsDay.drawn($0.name) } == ["Codex"])
    }

    /// The clock an hour past what the streams were read through: nothing of that hour was seen, so no length of time
    /// counts it (the lead's ruling on the feed's review). An agent may have stopped or begun working in that hour, so
    /// the page says how long each had run at 10:02 and no more.
    @Test func `no length of time is counted past what the streams were read through`() async throws {
        let reading = try AgentsDay.agents().reading(at: AgentsDay.now)
        let clock = Clock(AgentsDay.now.addingTimeInterval(3600))
        let read = Watermark(connections: .known(AgentsDay.now), processes: .known(AgentsDay.now), now: clock.now)
        let feed = AgentsDay.feed(clock: clock) { _ in
            AgentsReading(
                inputs: reading.inputs + [.watermark(read)], dayStart: reading.dayStart,
                connectionsCountedSince: reading.connectionsCountedSince, connections: reading.connections,
                sessions: reading.sessions, treatedAsBrowsers: [], possibleAgents: reading.possibleAgents,
                recognizesBots: reading.recognizesBots
            )
        }
        feed.setShown(true)
        await feed.settle()
        #expect(try Self.states(feed) == ["Running for 50 min", "Running for 1 h 15 min", "Running for 1 h 57 min"])
        #expect(try AgentsDay.list(feed.page).bots.map { AgentsDay.drawn($0.state) } == ["Always on · 19 days"])
    }

    @Test func `the source is never read on the main thread`() async throws {
        let agents = try AgentsDay.agents()
        let onMain = Mutex<[Bool]>([])
        let feed = AgentsDay.feed { moment in
            onMain.withLock { $0.append(pthread_main_np() != 0) }
            return agents.reading(at: moment)
        }
        feed.setShown(true)
        await feed.settle()
        #expect(onMain.withLock { $0 } == [false])
    }

    /// Each thing that hides the window hides Agents, and another section does.
    @Test(arguments: SystemPresenceTests.Hider.allCases)
    func `whatever hides the window stops the reads`(hider: SystemPresenceTests.Hider) async throws {
        let agents = try AgentsDay.agents()
        let feed = AgentsDay.feed { agents.reading(at: $0) }
        var presence = SystemPresence(windowIsOpen: true, section: .agents)
        feed.setShown(presence.canBeSeen(.agents))
        await feed.settle()
        #expect(feed.started == 1)
        hider.apply(true, to: &presence)
        feed.setShown(presence.canBeSeen(.agents))
        feed.refresh()
        await feed.settle()
        #expect(feed.started == 1 && !feed.isShown)
        hider.apply(false, to: &presence)
        presence.section = .activity
        feed.setShown(presence.canBeSeen(.agents))
        feed.refresh()
        await feed.settle()
        #expect(feed.started == 1)
        presence.section = .agents
        feed.setShown(presence.canBeSeen(.agents))
        await feed.settle()
        #expect(feed.started == 2)
    }

    // MARK: - Stale, hidden and closed reads

    /// Three reads asked for while the first is still out: the second is dropped before it begins and never asks the
    /// source, the third waits for neither, and the page is the third's, whatever the first gives back.
    @Test func `a read made stale by a later one publishes nothing, and one not yet begun never begins`() async throws {
        let agents = try AgentsDay.agents()
        let gate = Gate()
        let moments = Mutex<[Date]>([])
        let clock = Clock(AgentsDay.at(8, 30))
        let feed = AgentsDay.feed(clock: clock) { moment in
            moments.withLock { $0.append(moment) }
            await gate.pass()
            return agents.reading(at: moment)
        }
        feed.setShown(true)
        await gate.waitForArrivals(1)
        clock.set(AgentsDay.at(9, 0))
        feed.refresh()
        clock.set(AgentsDay.now)
        feed.refresh()
        await gate.waitForArrivals(2)
        await gate.letOneThrough()
        await AgentsDay.waits { feed.finished == 1 }
        #expect(feed.page == nil && feed.finished == 1)
        await gate.letOneThrough()
        await feed.settle()
        #expect(moments.withLock { $0 } == [AgentsDay.at(8, 30), AgentsDay.now])
        #expect(feed.started == 2 && feed.published == 1)
        #expect(try AgentsDay.list(feed.page).agents.count == 3)
    }

    @Test func `hidden while a read is out, nothing of it is published, and shown again it reads anew`() async throws {
        let agents = try AgentsDay.agents()
        let gate = Gate()
        let feed = AgentsDay.feed { moment in
            await gate.pass()
            return agents.reading(at: moment)
        }
        feed.setShown(true)
        await gate.waitForArrivals(1)
        feed.setShown(false)
        await gate.letOneThrough()
        await feed.settle()
        #expect(feed.page == nil && feed.finished == 1 && feed.published == 0)
        feed.setShown(true)
        await gate.waitForArrivals(2)
        await gate.letOneThrough()
        await feed.settle()
        #expect(feed.published == 1)
    }

    /// Hidden while the read waits on the network path's state, the source is never asked.
    @Test func `hidden before the source is asked, it is not asked`() async throws {
        let agents = try AgentsDay.agents()
        let gate = Gate()
        let connectivity = ActivityConnectivity { _ in
            await gate.pass()
            return false
        }
        let feed = AgentsDay.feed(connectivity: connectivity) { agents.reading(at: $0) }
        feed.setShown(true)
        await gate.waitForArrivals(1)
        feed.setShown(false)
        await gate.letOneThrough()
        await feed.settle()
        #expect(feed.started == 0 && feed.page == nil)
    }

    @Test func `closed while a read is out, it publishes nothing more and reads nothing more`() async throws {
        let agents = try AgentsDay.agents()
        let gate = Gate()
        let feed = AgentsDay.feed { moment in
            await gate.pass()
            return agents.reading(at: moment)
        }
        feed.setShown(true)
        await gate.waitForArrivals(1)
        feed.close()
        await gate.letOneThrough()
        await feed.settle()
        feed.setShown(true)
        feed.refresh()
        await feed.settle()
        #expect(feed.page == nil && feed.started == 1 && feed.published == 0)
        #expect(await gate.arrivals == 1)
    }

    /// A source that stops when it is told to is told so: the feed holds nothing up for a page nobody can see.
    @Test func `hidden, the read that is out is told to stop`() async {
        let gate = Gate()
        let wasStopped = Mutex(false)
        let feed = AgentsDay.feed { _ in
            await gate.pass()
            wasStopped.withLock { $0 = Task.isCancelled }
            return await AgentsDay.reading()
        }
        feed.setShown(true)
        await gate.waitForArrivals(1)
        feed.setShown(false)
        await gate.letOneThrough()
        await feed.settle()
        #expect(wasStopped.withLock { $0 })
    }
}

// MARK: - No source, the minute tick, and the session behind a row

extension AgentsFeedTests {
    /// The lead's ruling Q7: before the app reads sessions the section says so, at once, and reads nothing.
    @Test func `with no source it is Unavailable at once and reads nothing`() async {
        let context = ActivityDemoTests.context
        for feed in [AgentsFeed(source: nil, context: context, now: { .now }), AgentsFeed.unavailable()] {
            #expect(feed.page == .unavailable(AgentsUnavailable(title: "Agents aren't visible yet.")))
            feed.setShown(true)
            feed.refresh()
            await feed.settle()
            #expect(feed.page == .unavailable(AgentsUnavailable(title: "Agents aren't visible yet.")))
            #expect(feed.started == 0)
            #expect(!feed.isRefreshing, "nothing ticks for a page that no read can change")
        }
    }

    /// The view ticks once a minute while the feed says so: while Agents can be seen, whatever the page, since a page
    /// that is Unavailable now may be read a minute later.
    @Test func `the view is asked to tick only while Agents can be seen and there is something to read`() async {
        let reading = AgentsDay.reading(notices: [.registryRefused])
        let feed = AgentsDay.feed { _ in reading }
        #expect(!feed.isRefreshing)
        feed.setShown(true)
        #expect(feed.isRefreshing)
        await feed.settle()
        #expect(feed.page == .unavailable(AgentsUnavailable(.registryRefused)))
        #expect(feed.isRefreshing)
        feed.setShown(false)
        #expect(!feed.isRefreshing)
        feed.setShown(true)
        feed.close()
        #expect(!feed.isRefreshing)
    }

    @Test func `a row gives the session behind it, and a possible agent's row none`() async throws {
        let agents = try AgentsDay.agents()
        let feed = AgentsDay.feed { agents.reading(at: $0) }
        #expect(feed.session(of: AgentRow.Identity(1)) == nil)
        feed.setShown(true)
        await feed.settle()
        let list = try AgentsDay.list(feed.page)
        let given = (list.agents + list.bots).map { feed.session(of: $0.id) }
        let expected = try ["Claude Code", "Cursor", "Codex", "OpenClaw"].map {
            try AgentsDay.session(named: $0).subject.session
        }
        #expect(given == expected && !given.contains(nil))
        #expect(list.possibleAgents.map { feed.session(of: $0.id) } == [nil])
    }

    @Test func `a number is kept while its row is listed and never given to another`() throws {
        var identities = AgentsIdentities()
        let claude = try AgentsDay.session(named: "Claude Code")
        let other = try AgentsDay.another(like: claude)
        let first = identities.number(of: claude.subject)
        #expect(identities.number(of: claude.subject) == first)
        #expect(identities.number(of: other.subject) != first, "another session of the same agent")
        identities.endRead()
        #expect(identities.number(of: claude.subject) == first)
        identities.endRead()
        let second = identities.number(of: other.subject)
        #expect(second > first + 1, "gone for a read, it has a new number")
    }
}
