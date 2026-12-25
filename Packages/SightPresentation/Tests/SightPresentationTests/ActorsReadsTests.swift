// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPresentation
import Testing

/// The rules of when a read counts, over a page that only notes what it is told (views.md §16.3). That Glance keeps
/// each of them is held by its own suites (`GlanceActorsFeedTests`, `GlanceActorsRefreshTests`,
/// `GlanceActorsOpeningTests`, `GlanceActorsAgeTests`); here, what any page is told, and in which order.
@Suite(.hangCeiling)
@MainActor
struct ActorsReadsTests {
    typealias Clock = ActivityFeedTests.Clock

    static func reads(
        _ page: NotingPage,
        clock: Clock,
        refresh: GlanceActorsFeed.Refresh = .whenTold,
        limit: Gate? = nil
    ) -> ActorsReads<NotingPage> {
        let reads = ActorsReads<NotingPage>(
            refresh: refresh,
            now: { clock.now },
            waitForLimit: { await GlanceActorsFeedTests.pass(limit) },
            waitForCall: { await GlanceActorsFeedTests.pass(nil) }
        )
        reads.page = page
        return reads
    }

    /// The next build of the page, so many seconds after the first.
    static func build(_ reads: ActorsReads<NotingPage>, _ clock: Clock, at second: Double) async {
        clock.set(AgentsDay.now.addingTimeInterval(second))
        reads.show(isChanged: false)
        await reads.reading?.value
        await reads.wordingAgain?.value
    }

    @Test func `a page that is told is read, worded again after three minutes, and loads once it was away`() async {
        let (page, clock) = (NotingPage(), Clock(AgentsDay.now))
        let reads = Self.reads(page, clock: clock)
        await Self.build(reads, clock, at: 0)
        #expect(page.told == ["read at 0"])
        for second in [60.0, 179, 180, 181, 400] {
            await Self.build(reads, clock, at: second)
        }
        #expect(page.told == ["read at 0", "read at 0, said at 180"], "once, and with nothing read")
        reads.dayHasNewData()
        await reads.reading?.value
        reads.hide()
        await Self.build(reads, clock, at: 459)
        #expect(page.told.count == 3 && page.told.last == "read at 400", "away for less than a minute")
        reads.hide()
        await Self.build(reads, clock, at: 460)
        #expect(page.told.suffix(2) == ["loads", "read at 460"])
        reads.close()
        #expect(page.told.last == "loads" && reads.started == 3)
    }

    /// A page that reads something else first asks for this before it does, so that its first frame says nothing old.
    @Test func `what is a minute old is let go of before anything is read`() async {
        let (page, clock) = (NotingPage(), Clock(AgentsDay.now))
        let reads = Self.reads(page, clock: clock)
        reads.letGoOfWhatIsOld()
        await Self.build(reads, clock, at: 0)
        reads.hide()
        clock.set(AgentsDay.now.addingTimeInterval(59))
        #expect(!reads.isOld)
        reads.letGoOfWhatIsOld()
        #expect(page.told == ["read at 0"])
        clock.set(AgentsDay.now.addingTimeInterval(60))
        #expect(reads.isOld)
        reads.letGoOfWhatIsOld()
        #expect(page.told == ["read at 0", "loads"] && !reads.isOld)
        await Self.build(reads, clock, at: 60)
        #expect(page.told == ["read at 0", "loads", "read at 60"], "it loads once")
    }

    @Test func `a page with a minute of its own is read by that alone, and by a change of the network`() async {
        let (page, clock) = (NotingPage(), Clock(AgentsDay.now))
        let reads = Self.reads(page, clock: clock, refresh: .everyMinute)
        for second in [0.0, 30, 59, 60, 119] {
            await Self.build(reads, clock, at: second)
        }
        #expect(page.told == ["read at 0", "read at 60"])
        reads.show(isChanged: true)
        await reads.reading?.value
        #expect(page.told.last == "read at 119")
    }

    /// The page says so in the turn the limit passes, before the read that follows. What the source gives after that
    /// is of no read that counts.
    @Test func `a read that is given up is told, and what came meanwhile is read`() async throws {
        let (page, clock, gate, limit) = (NotingPage(), Clock(AgentsDay.now), Gate(), Gate())
        page.gate = gate
        let reads = Self.reads(page, clock: clock, limit: limit)
        reads.show(isChanged: false)
        await gate.waitForArrivals(1)
        reads.dayHasNewData()
        clock.set(AgentsDay.now.addingTimeInterval(10))
        let first = reads.limit
        await limit.waitForArrivals(1)
        await limit.letOneThrough()
        await first?.value
        #expect(page.told == ["gave up"])
        try #require(reads.started == 2)
        await gate.waitForArrivals(2)
        await gate.letOneThrough()
        await gate.letOneThrough()
        await reads.reading?.value
        #expect(page.told == ["gave up", "read at 10"])
        await limit.waitForArrivals(2)
        await limit.letOneThrough()
    }

    /// Nothing follows this read, so only that it was dropped keeps what it gives late off the page.
    @Test func `what a read gives after it was given up is not shown`() async {
        let (page, clock, gate, limit) = (NotingPage(), Clock(AgentsDay.now), Gate(), Gate())
        page.gate = gate
        let reads = Self.reads(page, clock: clock, limit: limit)
        reads.show(isChanged: false)
        await gate.waitForArrivals(1)
        await limit.waitForArrivals(1)
        await limit.letOneThrough()
        await reads.limit?.value
        await gate.letOneThrough()
        await reads.reading?.value
        #expect(page.told == ["gave up"] && reads.started == 1)
    }

    /// The limit is of the read and not of the page: ten seconds after a read that answered, what it gave stands.
    @Test func `the limit is called off once a read answers`() async {
        let (page, clock, limit) = (NotingPage(), Clock(AgentsDay.now), Gate())
        let reads = Self.reads(page, clock: clock, limit: limit)
        await Self.build(reads, clock, at: 0)
        await limit.waitForArrivals(1)
        await limit.letOneThrough()
        await reads.limit?.value
        #expect(page.told == ["read at 0"])
    }

    /// What was asked for before the page went is of a moment nobody looked at any more. The page is back before the
    /// source answers, so the read that is out then is another.
    @Test func `a read that was dropped tells nobody`() async throws {
        let (page, clock, gate) = (NotingPage(), Clock(AgentsDay.now), Gate())
        page.gate = gate
        let reads = Self.reads(page, clock: clock)
        reads.show(isChanged: false)
        let dropped = reads.reading
        await gate.waitForArrivals(1)
        reads.hide()
        clock.set(AgentsDay.now.addingTimeInterval(5))
        reads.show(isChanged: false)
        try #require(reads.started == 2)
        await gate.waitForArrivals(2)
        await gate.letOneThrough()
        await dropped?.value
        #expect(page.told.isEmpty)
        await gate.letOneThrough()
        await reads.reading?.value
        #expect(page.told == ["read at 5"])
    }

    /// The read is let finish and shown, and one more follows it at once.
    @Test func `data that comes during a read has one more follow it, however often it comes`() async throws {
        let (page, clock, gate) = (NotingPage(), Clock(AgentsDay.now), Gate())
        page.gate = gate
        let reads = Self.reads(page, clock: clock)
        reads.show(isChanged: false)
        let first = reads.reading
        await gate.waitForArrivals(1)
        for second in 1 ... 3 {
            clock.set(AgentsDay.now.addingTimeInterval(Double(second)))
            reads.dayHasNewData()
        }
        #expect(reads.started == 1)
        await gate.letOneThrough()
        await first?.value
        #expect(page.told == ["read at 0"])
        try #require(reads.started == 2)
        await gate.waitForArrivals(2)
        await gate.letOneThrough()
        await reads.reading?.value
        #expect(page.told == ["read at 0", "read at 3"] && reads.started == 2)
    }

    @Test func `with nothing to read from nothing is asked, and nothing is waited for`() async {
        let (page, clock) = (NotingPage(), Clock(AgentsDay.now))
        page.hasSource = false
        let reads = Self.reads(page, clock: clock)
        await Self.build(reads, clock, at: 0)
        reads.dayHasNewData()
        await Self.build(reads, clock, at: 300)
        #expect(reads.started == 0 && page.told.isEmpty && reads.limit == nil)
    }

    /// A page belongs to its popover or its window. Its reads do not keep it, and one that is out then tells nobody.
    @Test func `the reads of a page do not keep it`() async {
        let clock = Clock(AgentsDay.now)
        var page: NotingPage? = NotingPage()
        weak let gone = page
        let reads = page.map { Self.reads($0, clock: clock) }
        reads?.show(isChanged: false)
        page = nil
        #expect(gone == nil)
        await reads?.reading?.value
        reads?.show(isChanged: true)
        #expect(reads?.started == 1)
    }
}
