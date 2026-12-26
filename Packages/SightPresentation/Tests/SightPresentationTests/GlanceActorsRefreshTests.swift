// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// How old what Glance shows of the agents can get (views.md §16.3): what stands there as the strip comes back from a
/// dropdown, and when a feed reads that is told of new data. A test waits for things to happen, never for time to pass.
@Suite(.hangCeiling)
@MainActor
struct GlanceActorsRefreshTests {
    typealias Clock = ActivityFeedTests.Clock

    static let quiet = GlanceStatus(sentence: "All quiet.", detail: "2 agents working.")
    static let loading = GlanceStatus(sentence: "Vitals are live.", detail: nil)

    /// A feed of the sample day with a clock a test moves, which reads when it is told.
    static func told(_ clock: Clock, gate: Gate? = nil, limit: Gate? = nil) throws -> GlanceActorsFeed {
        let agents = try AgentsDay.agents()
        return GlanceActorsFeedTests.feed(clock: clock, refresh: .whenTold, limit: limit) { moment in
            await gate?.pass()
            return agents.reading(at: moment)
        }
    }

    /// A moment so many seconds after the sample day's now.
    static func later(_ seconds: Double) -> Date {
        AgentsDay.now.addingTimeInterval(seconds)
    }

    // MARK: From read to read

    /// By another number the row that is open would close, and by another agent's it would open that agent's places.
    @Test func `the feed keeps its rows' numbers from read to read`() async throws {
        let names = ["Claude Code", "OpenClaw"]
        let sessions = try names.map(AgentsDay.session(named:))
        let (all, fewer) = (AgentsDay.reading(sessions), AgentsDay.reading(Array(sessions.dropFirst())))
        let (clock, gone) = (Clock(AgentsDay.now), Self.later(60))
        let feed = GlanceActorsFeedTests.feed(clock: clock) { $0 == gone ? fewer : all }
        feed.show(.connected)
        await feed.settle()
        let first = try GlanceDay.list(feed.actors)
        #expect(GlanceDay.names(first) == names)
        clock.set(gone)
        feed.show(.connected)
        await feed.settle()
        let second = try GlanceDay.list(feed.actors)
        #expect(GlanceDay.names(second) == Array(names.dropFirst()))
        #expect(second.rows.map(\.id) == first.rows.dropFirst().map(\.id))
    }

    // MARK: Back from a dropdown

    /// What was so ten minutes ago is not shown as if it were so now, in the rows or in the header. The row that was
    /// open is open again once it is read.
    @Test(arguments: [GlanceActorsFeed.Refresh.everyMinute, .whenTold])
    func `after ten minutes on a dropdown the rows and the header load again`(
        refresh: GlanceActorsFeed.Refresh
    ) async throws {
        let agents = try AgentsDay.agents()
        let clock = Clock(AgentsDay.now)
        let feed = GlanceActorsFeedTests.feed(clock: clock, refresh: refresh) { agents.reading(at: $0) }
        feed.show(.connected)
        await feed.settle()
        let row = try #require(GlanceDay.list(feed.actors).rows.first).id
        feed.toggle(.row(row))
        await feed.settle()
        feed.hide()
        clock.set(Self.later(600))
        let started = feed.started
        feed.show(.connected)
        #expect(feed.actors == .loading(.activeNow) && feed.status == Self.loading)
        await feed.settle()
        #expect(feed.started == started + 1 && feed.status.sentence == "All quiet.")
        #expect(try GlanceActorsFeedTests.places(feed) != nil)
        #expect(try GlanceActorsFeedTests.lines(feed).last == "Idle 32 min")
    }

    @Test func `after a few seconds on a dropdown what was shown is there still`() async throws {
        let clock = Clock(AgentsDay.now)
        let feed = try await GlanceActorsFeedTests.shown(clock: clock)
        let shown = feed.actors
        feed.hide()
        clock.set(Self.later(59))
        feed.show(.connected)
        #expect(feed.actors == shown && feed.status == Self.quiet && feed.started == 1)
    }

    /// A read that a dropdown cut off says nothing of how old the rows are: those are of the read before it.
    @Test(arguments: [(cutOffAt: 10.0, back: 12.0, loads: false), (cutOffAt: 60.0, back: 62.0, loads: true)])
    func `a read cut off by a dropdown makes the rows no younger`(
        cutOffAt: Double, back: Double, loads: Bool
    ) async throws {
        let agents = try AgentsDay.agents()
        let (clock, gate) = (Clock(AgentsDay.now), Gate())
        let feed = GlanceActorsFeedTests.feed(clock: clock) { moment in
            await gate.pass()
            return agents.reading(at: moment)
        }
        feed.show(.connected)
        await gate.waitForArrivals(1)
        await gate.letOneThrough()
        await feed.settle()
        let shown = feed.actors
        clock.set(Self.later(cutOffAt))
        feed.show(.notConnected)
        await gate.waitForArrivals(2)
        feed.hide()
        clock.set(Self.later(back))
        feed.show(.connected)
        #expect(feed.actors == (loads ? .loading(.activeNow) : shown))
        #expect(feed.status == (loads ? Self.loading : Self.quiet))
        await gate.letOneThrough()
        await gate.waitForArrivals(3)
        await gate.letOneThrough()
        await feed.settle()
        #expect(feed.started == 3 && feed.status.sentence == "All quiet.")
    }

    /// That the day could not be read ten minutes ago says nothing of now either.
    @Test func `after ten minutes a read that failed is not said again`() async throws {
        let (clock, gate, limit) = (Clock(AgentsDay.now), Gate(), Gate())
        let feed = try Self.told(clock, gate: gate, limit: limit)
        feed.show(.connected)
        await gate.waitForArrivals(1)
        await limit.waitForArrivals(1)
        await limit.letOneThrough()
        await feed.settleLimit()
        #expect(feed.actors == .unavailable("Sight couldn't read today's connections."))
        feed.hide()
        clock.set(Self.later(600))
        feed.show(.connected)
        #expect(feed.actors == .loading(.activeNow))
        feed.close()
        await gate.letOneThrough()
    }

    // MARK: Told of new data

    /// Live mode has one clock, the one that brings the data. The feed has none of its own beside it: not before the
    /// first call, and not once a call was read either, for as long as none follows.
    @Test func `a feed that is told of new data reads on no timer of its own`() async throws {
        let clock = Clock(AgentsDay.now)
        let feed = try Self.told(clock)
        func stay(_ seconds: ClosedRange<Double>) async {
            for second in stride(from: seconds.lowerBound, through: seconds.upperBound, by: 1) {
                clock.set(Self.later(second))
                feed.show(.connected)
            }
            await feed.settle()
        }
        await stay(0 ... 900)
        #expect(feed.started == 1)
        for (call, minute) in [(1, "37"), (2, "52")] {
            feed.dayHasNewData()
            await feed.settle()
            #expect(feed.started == call + 1)
            #expect(try GlanceActorsFeedTests.lines(feed).last == "Idle \(minute) min")
            await stay(Double(call) * 900 ... Double(call + 1) * 900)
            #expect(feed.started == call + 1, "nothing was read after the call that was not told")
        }
    }

    /// Behind a dropdown it reads nothing, and does so once as the strip comes back, however often it was told. What
    /// was shown stands until then, since it is not a minute old.
    @Test func `told behind a dropdown it reads nothing until the strip is back`() async throws {
        let clock = Clock(AgentsDay.now)
        let feed = try Self.told(clock)
        feed.show(.connected)
        await feed.settle()
        let shown = feed.actors
        feed.hide()
        feed.dayHasNewData()
        feed.dayHasNewData()
        #expect(feed.started == 1)
        clock.set(Self.later(30))
        feed.show(.connected)
        #expect(feed.started == 2 && feed.actors == shown)
        await feed.settle()
        feed.show(.connected)
        #expect(feed.started == 2)
    }

    /// The day is not even asked for before somebody looks, and an opening reads once, as it does without being told.
    @Test func `told while Glance is closed it reads nothing, and an opening is as before`() async throws {
        let agents = try AgentsDay.agents()
        let clock = Clock(AgentsDay.now)
        var asked = 0
        let feed = GlanceActorsFeed(
            isOfLooks: false, refresh: .whenTold, now: { clock.now },
            waitForLimit: { await AgentsDay.untilCancelled() },
            source: {
                asked += 1
                return GlanceActorsFeed.Source(
                    AgentsSource { agents.reading(at: $0) }, context: ActivityDemoTests.context
                )
            }
        )
        feed.dayHasNewData()
        #expect(asked == 0 && feed.started == 0 && feed.actors == .loading(.activeNow))
        for opening in 1 ... 2 {
            feed.show(.connected)
            feed.show(.connected)
            await feed.settle()
            #expect(feed.started == opening && feed.status == Self.quiet)
            feed.close()
            feed.dayHasNewData()
            #expect(feed.started == opening && feed.actors == .loading(.activeNow))
        }
    }

    /// A read that takes longer than the time between two calls is let finish, or no read would ever be published.
    /// What came meanwhile is read once after it.
    @Test func `told while it reads, it finishes and then reads once more`() async throws {
        let (clock, gate) = (Clock(AgentsDay.now), Gate())
        let feed = try Self.told(clock, gate: gate)
        feed.show(.connected)
        await gate.waitForArrivals(1)
        for _ in 0 ..< 3 {
            feed.dayHasNewData()
        }
        #expect(feed.started == 1)
        clock.set(Self.later(60))
        await gate.letOneThrough()
        await gate.waitForArrivals(2)
        #expect(feed.started == 2 && feed.published == 1)
        #expect(try GlanceActorsFeedTests.lines(feed).last == "Idle 22 min")
        await gate.letOneThrough()
        await feed.settle()
        #expect(feed.started == 2 && feed.published == 2)
        #expect(try GlanceActorsFeedTests.lines(feed).last == "Idle 23 min")
    }

    /// What came during a read that did not answer is read after it was given up, and no later call is lost.
    @Test func `told during a read that does not answer, it reads again once that is given up`() async throws {
        let (clock, gate, limit) = (Clock(AgentsDay.now), Gate(), Gate())
        let feed = try Self.told(clock, gate: gate, limit: limit)
        feed.show(.connected)
        await gate.waitForArrivals(1)
        await limit.waitForArrivals(1)
        feed.dayHasNewData()
        await limit.letOneThrough()
        await gate.waitForArrivals(2)
        #expect(feed.started == 2 && feed.actors == .unavailable("Sight couldn't read today's connections."))
        await gate.letOneThrough()
        await gate.letOneThrough()
        await feed.settle()
        #expect(feed.status == Self.quiet && feed.started == 2)
    }

    @Test func `with no source, being told changes nothing`() {
        let feed = GlanceActorsFeed.unavailable()
        feed.show(.connected)
        feed.dayHasNewData()
        #expect(feed.started == 0 && feed.actors == .unavailable("Connections aren't visible yet."))
    }
}
