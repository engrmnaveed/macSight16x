// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// When Glance's agents are read, what of a read is published, and which part is open (views.md §16.3). A test waits
/// for things to happen, never for time to pass, and has a limit, so that one waiting for what never comes fails.
@Suite(.hangCeiling)
@MainActor
struct GlanceActorsFeedTests {
    typealias Clock = ActivityFeedTests.Clock

    /// A feed of a source with the guide's words. The limit of a read never passes unless a test gives `limit`, nor
    /// that of the first read's wait for a call unless it gives `callLimit`, nor the wait for a read that is soon again
    /// unless it gives `pauses`.
    static func feed(
        clock: Clock = .init(AgentsDay.now),
        isOfLooks: Bool = false,
        refresh: DayRefresh = .everyMinute,
        limit: Gate? = nil,
        callLimit: Gate? = nil,
        pauses: Pauses? = nil,
        _ reading: @escaping @Sendable (Date) async -> AgentsReading?
    ) -> GlanceActorsFeed {
        GlanceActorsFeed(
            isOfLooks: isOfLooks,
            refresh: refresh,
            now: { clock.now },
            waitForLimit: { await pass(limit) },
            waitForCall: { await pass(callLimit) },
            waitForSoon: Pauses.given(pauses),
            source: { GlanceActorsFeed.Source(
                AgentsSource(browsers: .sampleDay, reading: reading),
                context: ActivityDemoTests.context
            ) }
        )
    }

    /// Waits at a gate, or with none until its task is cancelled.
    nonisolated static func pass(_ gate: Gate?) async {
        if let gate {
            await gate.pass()
        } else {
            await AgentsDay.untilCancelled()
        }
    }

    /// A feed of the sample day, shown and read once.
    static func shown(clock: Clock = .init(AgentsDay.now)) async throws -> GlanceActorsFeed {
        let agents = try AgentsDay.agents()
        let feed = feed(clock: clock) { agents.reading(at: $0) }
        feed.show(.connected)
        await feed.settle()
        return feed
    }

    static func lines(_ feed: GlanceActorsFeed) throws -> [String?] {
        try GlanceDay.lines(GlanceDay.list(feed.actors))
    }

    /// The names of the places of the row that is open.
    static func places(_ feed: GlanceActorsFeed) throws -> [String]? {
        guard case let .row(_, places) = try GlanceDay.list(feed.actors).open else { return nil }
        return GlanceDay.titles(places)
    }

    // MARK: - Reading

    @Test func `nothing is read until the strip shows, then once, and again a minute later`() async throws {
        let agents = try AgentsDay.agents()
        let clock = Clock(AgentsDay.now)
        let feed = Self.feed(clock: clock) { agents.reading(at: $0) }
        #expect(feed.started == 0 && feed.actors == .loading(.activeNow))
        for second in 0 ... 59 {
            clock.set(AgentsDay.now.addingTimeInterval(Double(second)))
            feed.show(.connected)
        }
        await feed.settle()
        #expect(feed.started == 1 && feed.published == 1)
        #expect(try Self.lines(feed).last == "Idle 22 min")
        let before = try GlanceDay.list(feed.actors).rows.map(\.id)
        clock.set(AgentsDay.now.addingTimeInterval(60))
        feed.show(.connected)
        await feed.settle()
        #expect(feed.started == 2)
        #expect(try Self.lines(feed).last == "Idle 23 min")
        #expect(try GlanceDay.list(feed.actors).rows.map(\.id) == before)
    }

    @Test func `with the clock set back it reads at once`() async throws {
        let clock = Clock(AgentsDay.now)
        let feed = try await Self.shown(clock: clock)
        clock.set(AgentsDay.at(8, 30))
        feed.show(.connected)
        await feed.settle()
        #expect(feed.started == 2)
        #expect(try GlanceDay.names(GlanceDay.list(feed.actors)) == ["Codex", "OpenClaw"])
    }

    /// The header says "This Mac is offline." in the same second, so the rows may not go on saying who talks to whom.
    /// A path that is not known is not offline.
    @Test func `going offline and coming back are each read at once`() async throws {
        let feed = try await Self.shown()
        feed.show(.notConnected)
        await feed.settle()
        #expect(try Self.lines(feed).first == "Waiting for a connection")
        #expect(feed.status.detail == "This Mac is offline.")
        feed.show(.notConnected)
        #expect(feed.started == 2, "it is offline still")
        feed.show(nil)
        await feed.settle()
        #expect(feed.started == 3)
        #expect(try Self.lines(feed).first == "Talking to Anthropic")
        feed.show(.connected)
        #expect(feed.started == 3)
    }

    @Test func `the day is asked for once, and only when the strip shows`() async throws {
        let agents = try AgentsDay.agents()
        let now = AgentsDay.now
        var asked = 0
        let feed = GlanceActorsFeed(isOfLooks: false, refresh: .everyMinute, now: { now }, source: {
            asked += 1
            return GlanceActorsFeed.Source(
                AgentsSource(browsers: .sampleDay) { agents.reading(at: $0) }, context: ActivityDemoTests.context
            )
        })
        #expect(asked == 0)
        feed.show(.connected)
        feed.show(.notConnected)
        await feed.settle()
        #expect(asked == 1)
    }

    // MARK: - A part that opens

    @Test func `a row opens once its places are read, and closes at once`() async throws {
        let feed = try await Self.shown()
        let row = try #require(GlanceDay.list(feed.actors).rows.first)
        feed.toggle(.row(row.id))
        #expect(try Self.places(feed) == nil, "nothing is drawn open and empty")
        await feed.settle()
        #expect(try Self.places(feed) == ["npm", "GitHub", "Anthropic"])
        feed.toggle(.row(row.id))
        #expect(try Self.places(feed) == nil)
        // Its places are still those of the last read, so it opens with no other.
        let started = feed.started
        feed.toggle(.row(row.id))
        #expect(try Self.places(feed)?.count == 3 && feed.started == started)
    }

    @Test func `one part is open at a time`() async throws {
        let feed = try await Self.shown()
        let rows = try GlanceDay.list(feed.actors).rows
        feed.toggle(.row(rows[0].id))
        await feed.settle()
        feed.toggle(.row(rows[1].id))
        #expect(try Self.places(feed)?.first == "npm", "the one before stands until the next can take its place")
        await feed.settle()
        guard case let .row(open, _) = try GlanceDay.list(feed.actors).open else {
            Issue.record("no row is open")
            return
        }
        #expect(open == rows[1].id)
    }

    /// The minute's read goes on with the row the person opened, and one asked for before the row was closed does not
    /// open it again.
    @Test func `a read keeps the row open, and never opens one that was closed meanwhile`() async throws {
        let agents = try AgentsDay.agents()
        let clock = Clock(AgentsDay.now)
        let gate = Gate()
        let feed = Self.feed(clock: clock) { moment in
            await gate.pass()
            return agents.reading(at: moment)
        }
        func next(_ arrivals: Int, _ change: () -> Void = {}) async {
            await gate.waitForArrivals(arrivals)
            change()
            await gate.letOneThrough()
            await feed.settle()
        }
        feed.show(.connected)
        await next(1)
        let row = try #require(GlanceDay.list(feed.actors).rows.first).id
        feed.toggle(.row(row))
        await next(2)
        #expect(try Self.places(feed) != nil)
        clock.set(AgentsDay.now.addingTimeInterval(60))
        feed.show(.connected)
        await next(3)
        #expect(try Self.places(feed) != nil)
        clock.set(AgentsDay.now.addingTimeInterval(120))
        feed.show(.connected)
        await next(4) { feed.toggle(.row(row)) }
        #expect(try Self.places(feed) == nil)
    }
}

// MARK: - Hidden and closed

extension GlanceActorsFeedTests {
    /// A dropdown stands in the strip's place for a moment: what was shown is there when it goes, and the day is added
    /// up again only once its minute has passed.
    @Test func `hidden, it reads nothing and keeps what it had`() async throws {
        let clock = Clock(AgentsDay.now)
        let feed = try await Self.shown(clock: clock)
        let before = feed.actors
        feed.hide()
        feed.toggle(.online)
        #expect(feed.actors == before)
        clock.set(AgentsDay.now.addingTimeInterval(30))
        feed.show(.connected)
        #expect(feed.started == 1 && feed.actors == before)
        feed.hide()
        clock.set(AgentsDay.now.addingTimeInterval(60))
        await feed.settle()
        #expect(feed.started == 1)
        feed.show(.connected)
        await feed.settle()
        #expect(feed.started == 2)
    }

    /// A read that a dropdown cut off gave nothing, so it is asked for again as the strip comes back.
    @Test func `hidden while it reads, it reads again when the strip is back`() async throws {
        let agents = try AgentsDay.agents()
        let gate = Gate()
        let feed = Self.feed { moment in
            await gate.pass()
            return agents.reading(at: moment)
        }
        feed.show(.connected)
        await gate.waitForArrivals(1)
        feed.hide()
        await gate.letOneThrough()
        await feed.settle()
        #expect(feed.published == 0 && feed.actors == .loading(.activeNow))
        feed.show(.connected)
        await gate.waitForArrivals(2)
        await gate.letOneThrough()
        await feed.settle()
        #expect(feed.started == 2 && feed.published == 1)
    }

    @Test func `closed, it lets go of what it showed, and a read that was out publishes nothing`() async throws {
        let agents = try AgentsDay.agents()
        let gate = Gate()
        let feed = Self.feed { moment in
            await gate.pass()
            return agents.reading(at: moment)
        }
        feed.show(.connected)
        await gate.waitForArrivals(1)
        feed.close()
        await gate.letOneThrough()
        await feed.settle()
        #expect(feed.actors == .loading(.activeNow) && feed.published == 0)
        feed.show(.connected)
        await gate.waitForArrivals(2)
        await gate.letOneThrough()
        await feed.settle()
        #expect(feed.status.sentence == "All quiet.")
        feed.close()
        #expect(feed.actors == .loading(.activeNow))
        #expect(feed.status == GlanceStatus(sentence: "Vitals are live.", detail: nil))
    }

    /// An opening reads, however short a time ago the last one did: Glance let go of its rows as it closed, and what
    /// loads may not stand there until a minute is over.
    @Test func `opened again within the minute, it reads again`() async throws {
        let clock = Clock(AgentsDay.now)
        let feed = try await Self.shown(clock: clock)
        feed.close()
        clock.set(AgentsDay.now.addingTimeInterval(5))
        feed.show(.connected)
        #expect(feed.started == 2 && feed.actors == .loading(.activeNow))
        await feed.settle()
        #expect(try GlanceDay.list(feed.actors).rows.count == 4)
        #expect(feed.status.sentence == "All quiet.")
    }

    /// What loads stands under the heading that the rows will have, from the first opening on.
    @Test func `a day of looks loads under its own heading`() async throws {
        let looked = try GlanceDay.looked().reading
        let told = Self.feed(isOfLooks: true) { _ in looked }
        #expect(told.actors == .loading(.runningNow))
        let untold = Self.feed { _ in looked }
        #expect(untold.actors == .loading(.activeNow))
        untold.show(.connected)
        await untold.settle()
        #expect(untold.status == GlanceStatus(sentence: "Vitals are live.", detail: "3 agents running."))
        untold.close()
        #expect(untold.actors == .loading(.runningNow), "the last read said which day it is")
    }

    /// A source that never answers, and is told so by nothing but its limit.
    @Test func `a read that does not answer in time is given up, and the next one is published`() async throws {
        let agents = try AgentsDay.agents()
        let (gate, limit) = (Gate(), Gate())
        let clock = Clock(AgentsDay.now)
        let feed = Self.feed(clock: clock, limit: limit) { moment in
            await gate.pass()
            return agents.reading(at: moment)
        }
        feed.show(.connected)
        await gate.waitForArrivals(1)
        await limit.waitForArrivals(1)
        await limit.letOneThrough()
        await feed.settleLimit()
        #expect(feed.actors == .unavailable("Sight couldn't read today's connections."))
        #expect(feed.status == GlanceStatus(sentence: "Vitals are live.", detail: nil))
        feed.show(.connected)
        #expect(feed.started == 1, "the next is a minute later")
        clock.set(AgentsDay.now.addingTimeInterval(60))
        feed.show(.connected)
        await gate.waitForArrivals(2)
        await gate.letOneThrough()
        await gate.letOneThrough()
        await feed.settle()
        #expect(try GlanceDay.list(feed.actors).rows.count == 4)
    }

    // MARK: - The header

    /// Told in the same turn, so that the sentence at the top is never of another read than the rows.
    @Test func `the header is told of a read in the turn its rows are published`() async throws {
        let agents = try AgentsDay.agents()
        let feed = Self.feed { agents.reading(at: $0) }
        var said: [String] = []
        feed.onRead = {
            let rows = (try? GlanceDay.list(feed.actors).rows.count) ?? 0
            said.append("\(rows) · \(feed.status.sentence)")
        }
        feed.show(.connected)
        await feed.settle()
        #expect(said == ["4 · All quiet."])
    }

    /// Ruling R3 (a) on M2-14: where Sight cannot see connections, no path leads to "All quiet." or to a count of
    /// agents. Live mode is such a build, whatever else is known.
    @Test func `with no source nothing is read, and the header never says that all is quiet`() async {
        let now = AgentsDay.now
        let refused = GlanceActorsFeed(isOfLooks: false, refresh: .everyMinute, now: { now }, source: { nil })
        for feed in [GlanceActorsFeed.unavailable(), refused] {
            for connectivity in [NetworkConnectivity.connected, .notConnected, nil, .connected] {
                feed.show(connectivity)
                await feed.settle()
                #expect(feed.actors == .unavailable("Connections aren't visible yet."))
                let detail = connectivity == .notConnected ? "This Mac is offline." : nil
                #expect(feed.status == GlanceStatus(sentence: "Vitals are live.", detail: detail))
            }
            feed.toggle(.online)
            feed.close()
            #expect(feed.actors == .unavailable("Connections aren't visible yet.") && feed.started == 0)
        }
    }
}
