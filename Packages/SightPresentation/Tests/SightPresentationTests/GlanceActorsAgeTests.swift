// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// How long Glance says of what it read that it is so now, where a feed is told of new data and is not (views.md
/// §16.3): three minutes, by the age of what stands there. Then the same day is worded as one read too short a way,
/// and nothing is read for that.
@Suite(.hangCeiling)
@MainActor
struct GlanceActorsAgeTests {
    typealias Clock = ActivityFeedTests.Clock

    static let behind = "Sight has read connections only through 10:02, so any made since then may not be counted."

    /// A quarter of an hour after the sample day's now.
    static let later = AgentsDay.at(10, 17)

    /// A feed that is told, of a day by the moment it is read at, with how often it was read.
    static func told(
        _ clock: Clock,
        limit: Gate? = nil,
        gate: Gate? = nil,
        looked: Bool = false
    ) throws -> (feed: GlanceActorsFeed, reads: CallCount) {
        let (agents, reads) = try (AgentsDay.agents(), CallCount())
        let later = Self.later
        let (looks, laterLooks) = try (GlanceDay.looked().reading, GlanceDay.looked(at: later).reading)
        let feed = GlanceActorsFeedTests.feed(
            clock: clock, isOfLooks: looked, refresh: .whenTold, limit: limit
        ) { moment in
            reads.add()
            await gate?.pass()
            guard looked else { return agents.reading(at: moment) }
            return moment < later ? looks : laterLooks
        }
        return (feed, reads)
    }

    /// The strip's next build, so many seconds after the sample day's now, and what it words again.
    static func build(_ feed: GlanceActorsFeed, _ clock: Clock, at second: Double) async {
        clock.set(AgentsDay.now.addingTimeInterval(second))
        feed.show(.connected)
        await feed.settleWordingAgain()
    }

    /// Whether nothing under the strip or in its header is said to be so now.
    static func saysNothingOfNow(_ feed: GlanceActorsFeed) throws {
        let list = try GlanceDay.list(feed.actors)
        #expect(list.notice == behind && list.online == nil && list.rows.count == 4)
        for line in try GlanceActorsFeedTests.lines(feed) {
            let line = try #require(line)
            #expect(line.hasPrefix("Running for ") || line.hasPrefix("Always on"), "\(line)")
        }
        for row in list.rows {
            #expect(AgentsDay.drawn(row.opens?.show)?.contains(" was ") == true)
        }
        #expect(feed.status.detail == nil, "nobody is counted")
    }

    @Test(arguments: [false, true])
    func `three minutes after it was read nothing is said to be so now, and nothing is read for that`(
        looked: Bool
    ) async throws {
        let clock = Clock(AgentsDay.now)
        let (feed, reads) = try Self.told(clock, looked: looked)
        feed.show(.connected)
        await feed.settle()
        let (shown, said) = (feed.actors, feed.status)
        let ofNow = looked ? "Connected to " : "Talking to "
        #expect(try GlanceActorsFeedTests.lines(feed).contains { $0?.hasPrefix(ofNow) == true })
        await Self.build(feed, clock, at: 179)
        #expect(feed.actors == shown && feed.status == said)
        let ids = try GlanceDay.list(shown).rows.map(\.id)
        await Self.build(feed, clock, at: 180)
        try Self.saysNothingOfNow(feed)
        #expect(try GlanceDay.list(shown).heading == (looked ? .runningNow : .activeNow))
        #expect(try GlanceDay.list(feed.actors).heading == (looked ? .running : .active), "nor in the heading")
        #expect(try Set(GlanceDay.list(feed.actors).rows.map(\.id)) == Set(ids), "each row is the one it was")
        let sentence = looked ? "Vitals are live." : "Sight can't tell right now if all is quiet."
        #expect(feed.status.sentence == sentence)
        // Once, however long nothing comes: each second would give the same words.
        let old = feed.actors
        let once = try #require(feed.wordingAgain)
        for second in stride(from: 181.0, through: 900, by: 1) {
            await Self.build(feed, clock, at: second)
        }
        #expect(feed.actors == old && feed.published == 2 && feed.wordingAgain == once)
        #expect(feed.started == 1 && reads.value == 1, "the source was asked once")
        // A call is read as ever, and what it finds is so now.
        feed.dayHasNewData()
        await feed.settle()
        #expect(feed.started == 2 && feed.published == 3)
        #expect(try GlanceDay.list(feed.actors).notice == nil)
        #expect(try looked || GlanceActorsFeedTests.lines(feed).last == "Idle 37 min")
    }

    /// By the age of what stands there and never by the last call: a call each minute whose reads are not answered
    /// leaves it as it is, and so does a press that asks for a read again and again.
    @Test func `a read that is asked for makes what is shown no younger, and goes on`() async throws {
        let (clock, gate) = (Clock(AgentsDay.now), Gate())
        let (feed, reads) = try Self.told(clock, gate: gate)
        feed.show(.connected)
        await gate.waitForArrivals(1)
        await gate.letOneThrough()
        await feed.settle()
        await Self.build(feed, clock, at: 175)
        feed.dayHasNewData()
        await gate.waitForArrivals(2)
        await Self.build(feed, clock, at: 179)
        #expect(try GlanceActorsFeedTests.lines(feed).first == "Talking to Anthropic")
        await Self.build(feed, clock, at: 180)
        try Self.saysNothingOfNow(feed)
        #expect(feed.started == 2 && reads.value == 2)
        await gate.letOneThrough()
        await feed.settle()
        let list = try GlanceDay.list(feed.actors)
        #expect(list.notice == nil && feed.status.sentence == "All quiet.", "its day takes the place of the old one")
        // That one is of when it was asked for, and three minutes count from there.
        await Self.build(feed, clock, at: 354)
        #expect(try GlanceDay.list(feed.actors) == list)
        await Self.build(feed, clock, at: 355)
        #expect(try GlanceDay.list(feed.actors).notice != nil && feed.started == 2)
    }

    /// The row a person opened stays open. Its places are the day's, of the same reading.
    @Test func `the row that is open stays open`() async throws {
        let clock = Clock(AgentsDay.now)
        let (feed, reads) = try Self.told(clock)
        feed.show(.connected)
        await feed.settle()
        let row = try #require(GlanceDay.list(feed.actors).rows.first).id
        feed.toggle(.row(row))
        await feed.settle()
        let places = try #require(try GlanceActorsFeedTests.places(feed))
        await Self.build(feed, clock, at: 180)
        try Self.saysNothingOfNow(feed)
        #expect(try GlanceActorsFeedTests.places(feed) == places && reads.value == 2)
        feed.toggle(.row(row))
        #expect(try GlanceActorsFeedTests.places(feed) == nil)
        #expect(try GlanceDay.list(feed.actors).heading == .active)
        feed.close()
        #expect(feed.actors == .loading(.activeNow), "what loads next is of now")
    }

    /// The Mac slept with Glance open, or its clock was set back by as much: neither says that the day is as it was.
    @Test(arguments: [28800.0, -180, -3600])
    func `it goes by the clock, whichever way it went`(_ seconds: Double) async throws {
        let clock = Clock(AgentsDay.now)
        let (feed, reads) = try Self.told(clock)
        feed.show(.connected)
        await feed.settle()
        await Self.build(feed, clock, at: seconds)
        try Self.saysNothingOfNow(feed)
        #expect(reads.value == 1)
    }

    /// There are no rows to say anything of now, and what stands there says why.
    @Test func `after a read that was given up the words stay`() async throws {
        let (clock, gate, limit) = (Clock(AgentsDay.now), Gate(), Gate())
        let (feed, _) = try Self.told(clock, limit: limit, gate: gate)
        feed.show(.connected)
        await gate.waitForArrivals(1)
        await limit.waitForArrivals(1)
        await limit.letOneThrough()
        await feed.settleLimit()
        let words = GlanceActors.unavailable("Sight couldn't read today's connections.")
        #expect(feed.actors == words)
        await Self.build(feed, clock, at: 600)
        #expect(feed.actors == words && feed.started == 1 && feed.published == 1)
        await gate.letOneThrough()
    }

    /// A day that was shown before goes with the read that was given up. Kept, it would be worded again three minutes
    /// later, and its rows would take the place of the words.
    @Test func `the day shown before a read that was given up doesn't come back`() async throws {
        let (clock, gate, limit) = (Clock(AgentsDay.now), Gate(), Gate())
        let (feed, _) = try Self.told(clock, limit: limit, gate: gate)
        feed.show(.connected)
        await gate.waitForArrivals(1)
        await gate.letOneThrough()
        await feed.settle()
        #expect(try GlanceDay.list(feed.actors).rows.count == 4)
        clock.set(AgentsDay.now.addingTimeInterval(60))
        feed.dayHasNewData()
        await limit.waitForArrivals(2)
        // The first read's limit is still at its gate, with nothing left to give up.
        await limit.letOneThrough()
        await limit.letOneThrough()
        await feed.settleLimit()
        let words = GlanceActors.unavailable("Sight couldn't read today's connections.")
        #expect(feed.actors == words)
        await Self.build(feed, clock, at: 240)
        #expect(feed.actors == words && feed.published == 2 && feed.wordingAgain == nil)
        await gate.letOneThrough()
    }

    /// Back from a dropdown what is a minute old loads and is read again, so there it never comes to this.
    @Test func `back from a dropdown after three minutes the rows load, and are worded once`() async throws {
        let clock = Clock(AgentsDay.now)
        let (feed, reads) = try Self.told(clock)
        feed.show(.connected)
        await feed.settle()
        feed.hide()
        await Self.build(feed, clock, at: 180)
        #expect(feed.actors == .loading(.activeNow) && feed.wordingAgain == nil)
        await feed.settle()
        #expect(try GlanceDay.list(feed.actors).notice == nil && reads.value == 2)
    }

    /// Glance closes in the moment between. Nothing of the old day is there when it is opened again.
    @Test func `closed while it is worded again, nothing of it is shown`() async throws {
        let clock = Clock(AgentsDay.now)
        let (feed, _) = try Self.told(clock)
        feed.show(.connected)
        await feed.settle()
        clock.set(AgentsDay.now.addingTimeInterval(180))
        feed.show(.connected)
        #expect(feed.wordingAgain != nil)
        feed.close()
        await feed.settleWordingAgain()
        #expect(feed.actors == .loading(.activeNow) && feed.status.sentence == "Vitals are live.")
    }

    /// Demo mode's feed reads each minute by its own clock, so nothing there gets as old.
    @Test func `a feed with a minute of its own reads instead`() async throws {
        let agents = try AgentsDay.agents()
        let clock = Clock(AgentsDay.now)
        let feed = GlanceActorsFeedTests.feed(clock: clock) { agents.reading(at: $0) }
        feed.show(.connected)
        await feed.settle()
        await Self.build(feed, clock, at: 180)
        await feed.settle()
        #expect(feed.started == 2 && feed.wordingAgain == nil)
        #expect(try GlanceDay.list(feed.actors).notice == nil)
    }
}
