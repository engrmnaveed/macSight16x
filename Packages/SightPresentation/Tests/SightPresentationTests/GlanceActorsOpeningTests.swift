// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The first read of an opening, by a feed that is told of new data (views.md §16.3): it waits for the call that says
/// the day was brought, and for a second at most, so that an ordinary opening reads once and shows what was just
/// brought. A test ends that second itself.
@Suite(.hangCeiling)
@MainActor
struct GlanceActorsOpeningTests {
    /// A feed of the sample day that is told, with the second it waits held at a gate.
    static func told(
        _ second: Gate, gate: Gate? = nil, refresh: GlanceActorsFeed.Refresh = .whenTold
    ) throws -> GlanceActorsFeed {
        let agents = try AgentsDay.agents()
        return GlanceActorsFeedTests.feed(refresh: refresh, callLimit: second) { moment in
            await gate?.pass()
            return agents.reading(at: moment)
        }
    }

    static func isLoading(_ feed: GlanceActorsFeed) -> Bool {
        feed.actors == .loading(.activeNow) && feed.started == 0
    }

    /// Ends the second that the first read waits, once it is waited for.
    static func pass(_ second: Gate, of feed: GlanceActorsFeed) async {
        await second.waitForArrivals(1)
        await second.letOneThrough()
        await feed.settleFirstRead()
    }

    // MARK: The three cases

    @Test func `the call comes first, and the opening reads once, with what was brought`() async throws {
        let second = Gate()
        let feed = try Self.told(second)
        feed.open()
        for _ in 0 ..< 3 {
            feed.show(.connected)
            #expect(Self.isLoading(feed), "the blocks stand until then")
        }
        await second.waitForArrivals(1)
        feed.dayHasNewData()
        #expect(feed.started == 1)
        await feed.settle()
        #expect(try GlanceDay.list(feed.actors).rows.count == 4)
        // Its second passes later, and nothing is read for that.
        await second.letOneThrough()
        feed.show(.connected)
        await feed.settle()
        #expect(feed.started == 1 && feed.published == 1)
    }

    /// The store is busy, so what is there is read, and the call when it comes.
    @Test func `the second passes first, and a call after it is read too`() async throws {
        let (second, gate) = (Gate(), Gate())
        let feed = try Self.told(second, gate: gate)
        feed.open()
        feed.show(.connected)
        #expect(Self.isLoading(feed))
        await Self.pass(second, of: feed)
        #expect(feed.started == 1)
        await gate.waitForArrivals(1)
        // While that read is out the call waits for it, as at any time.
        feed.dayHasNewData()
        #expect(feed.started == 1)
        await gate.letOneThrough()
        await gate.waitForArrivals(2)
        await gate.letOneThrough()
        await feed.settle()
        #expect(feed.started == 2)
        feed.dayHasNewData()
        #expect(feed.started == 3, "and a later one at once")
        await gate.waitForArrivals(3)
        await gate.letOneThrough()
        await feed.settle()
    }

    /// Glance reads the vitals before its strip shows, and the day can be brought in that time.
    @Test func `a call that comes before the strip shows counts, and so does a second that passes before it`(
    ) async throws {
        let called = try Self.told(Gate())
        called.open()
        called.dayHasNewData()
        #expect(Self.isLoading(called), "nothing is read of a day nobody looks at")
        called.show(.connected)
        #expect(called.started == 1)
        await called.settle()
        let second = Gate()
        let late = try Self.told(second)
        late.open()
        await Self.pass(second, of: late)
        #expect(Self.isLoading(late))
        late.show(.connected)
        #expect(late.started == 1)
        await late.settle()
    }

    // MARK: What must not end the wait

    /// The strip's first word of the network is a change from nothing, and is read at once at any other time.
    @Test func `the Mac being offline is no reason to read before the call`() async throws {
        let feed = try Self.told(Gate())
        feed.open()
        for connectivity in [NetworkConnectivity.notConnected, .connected, .notConnected] {
            feed.show(connectivity)
            #expect(Self.isLoading(feed))
        }
        #expect(feed.status.detail == "This Mac is offline.")
        feed.dayHasNewData()
        await feed.settle()
        #expect(feed.started == 1)
        #expect(try GlanceActorsFeedTests.lines(feed).first == "Waiting for a connection")
    }

    /// It is one wait for an opening: behind a dropdown it goes on, and nothing is read there. Back on the strip it
    /// reads at once if the call came meanwhile or the second is over.
    @Test(arguments: [true, false])
    func `a dropdown opened in that second neither ends the wait nor begins another`(isCalled: Bool) async throws {
        let second = Gate()
        let feed = try Self.told(second)
        feed.open()
        feed.show(.connected)
        feed.hide()
        feed.show(.connected)
        #expect(Self.isLoading(feed), "back before either, it waits still")
        feed.hide()
        if isCalled {
            feed.dayHasNewData()
        } else {
            await Self.pass(second, of: feed)
        }
        #expect(Self.isLoading(feed))
        #expect(await second.arrivals <= 1)
        feed.show(.connected)
        #expect(feed.started == 1)
        await feed.settle()
        #expect(feed.status.sentence == "All quiet.")
    }

    @Test func `closed in that second it reads nothing, and the next opening waits again`() async throws {
        let second = Gate()
        let feed = try Self.told(second)
        feed.open()
        feed.show(.connected)
        await second.waitForArrivals(1)
        feed.close()
        await second.letOneThrough()
        feed.dayHasNewData()
        #expect(Self.isLoading(feed))
        feed.open()
        feed.show(.connected)
        #expect(Self.isLoading(feed))
        await second.waitForArrivals(2)
        await second.letOneThrough()
        await feed.settleFirstRead()
        #expect(feed.started == 1)
        await feed.settle()
    }

    // MARK: Who does not wait

    /// Nothing calls in demo mode, so its first read is asked for as the strip shows.
    @Test func `a feed with a minute of its own reads as the strip shows`() async throws {
        let second = Gate()
        let feed = try Self.told(second, refresh: .everyMinute)
        feed.open()
        feed.show(.connected)
        #expect(feed.started == 1)
        await feed.settle()
        #expect(await second.arrivals == 0)
    }

    @Test func `a feed with no source waits for nothing`() {
        let feed = GlanceActorsFeed.unavailable()
        feed.open()
        feed.show(.connected)
        #expect(feed.firstRead.wait == nil && feed.actors == .unavailable("Connections aren't visible yet."))
    }

    /// The second is the lead's ruling: longer than the day takes to be brought, and short for an eye on the blocks.
    @Test func `the wait is a second`() {
        #expect(GlanceFirstRead.limit == .seconds(1))
    }
}
