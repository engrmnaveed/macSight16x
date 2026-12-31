// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// How the Now page's lines since the last look are told the day (views.md §16.5): by a source of their own, from the
/// day's start at a new look and then only what is new, since a page is told each connection once and keeps none.
/// Activity's own day is told once for both pages.
@Suite(.hangCeiling)
@MainActor
struct NowSinceLookTests {
    typealias Day = NowActivityTests
    typealias Clock = ActivityFeedTests.Clock

    static let look = Day.at(9, 43)

    /// The same source, with its asks noted.
    static func noted(_ source: DaySource, _ asks: Asks) -> DaySource {
        .telling(coverage: source.coverage) { position, moment in
            await asks.note(position)
            return try await source.tell(from: position, at: moment)
        }
    }

    /// The sample day in parts of so many changes, each read as far as it goes, as a stored day's are.
    static func inParts(_ activity: DemoActivity, of size: Int) -> DaySource {
        .giving { position, moment in
            let (changes, told) = (activity.inputs(through: moment).dropLast(), Int(position?.mark ?? 0))
            let part = Array(changes.dropFirst(told).prefix(size))
            let mark = told + part.count
            let hasMore = mark < changes.count
            return LedgerInputs.onward(position, mark: UInt64(mark), part, hasMore: hasMore)
                .read(through: hasMore ? part.compactMap(\.moment).max() ?? NetworkDay.midnight : moment)
        }
    }

    static func feed(
        _ source: DaySource, sensitiveReads: (@Sendable (Date) -> [SensitiveRead])? = nil
    ) -> ActivityFeed {
        let now = AgentsDay.now
        return .of(source, sensitiveReads: sensitiveReads, context: ActivityDemoTests.context, now: { now })
    }

    /// What came since the look, by a source that tells all of the day in one part.
    static func atOnce(_ activity: DemoActivity) async throws -> [Day.Said] {
        try await Day.said(Day.newest(feed(.sampleDay(activity, hasStarts: false)), lastLook: look).lines)
    }

    // MARK: How it is told

    /// The minute's reads with one look, and then another look.
    @Test func `a new look is told the day from its start, and each read after it only what is new`() async throws {
        let activity = try ActivityDemoTests.activity()
        let (day, lines) = (Asks(), Asks())
        let feed = Self.feed(
            Self.noted(.sampleDay(activity), day), sensitiveReads: { activity.sensitiveReads(through: $0) }
        )
        let source = Self.noted(.sampleDay(activity), lines)
        for (minute, look) in [(585, nil), (590, 583), (595, 583), (600, 590), (602, 590)] {
            let look = look.map { Day.at(0, $0) }
            let told = try await Day.newest(feed, at: Day.at(0, minute), lastLook: look, since: source)
            let fresh = try await Day.newest(Day.feed(seenBy: .everything), at: Day.at(0, minute), lastLook: look)
            #expect(told.lines?.heading == fresh.lines?.heading)
            #expect(Day.said(told.lines) == Day.said(fresh.lines), "as one that is told all of it at once")
        }
        #expect(await lines.fromStart == [true, false, true, false], "with no look nobody asks it")
        #expect(await day.fromStart == [true, false, false, false, false], "one telling for both pages")
    }

    /// A stored day comes in parts, and a read ends with the last of them.
    @Test(arguments: [1, 7, 1000])
    func `told in parts, what came since the look is what is told at once`(size: Int) async throws {
        let activity = try ActivityDemoTests.activity()
        let whole = try await Self.atOnce(activity)
        let parts = Self.inParts(activity, of: size)
        let told = try await Day.newest(Self.feed(parts), lastLook: Self.look, since: parts)
        #expect(Day.said(told.lines) == whole && whole.count == 5)
        #expect(told.lines?.heading == .sinceYouLooked)
    }

    /// A read can be dropped between two parts, by its limit or since the page went. By the limit, the next one goes on
    /// from the part it had, or a long day would be begun again each minute and never told whole. With the page gone,
    /// nobody would let go of what it had, also where the read was too far on to be stopped and gives its lines.
    @Test(arguments: [(true, false), (true, true), (false, true)])
    func `a read dropped between two parts leaves them to the next, unless the page went`(
        isStopped: Bool, goes: Bool
    ) async throws {
        let activity = try ActivityDemoTests.activity()
        let (asks, gate) = (Asks(), Gate())
        let parts = Self.inParts(activity, of: 100)
        let source = DaySource.telling { position, moment in
            await asks.note(position)
            if await asks.from.count == 2 {
                await gate.pass()
            }
            return try await parts.tell(from: position, at: moment)
        }
        let feed = Self.feed(.sampleDay(activity, hasStarts: false))
        let dropped = Task {
            await feed.newestLines(
                through: AgentsDay.now, lastLook: Self.look, agents: Day.agents, since: source, budget: Self.paused()
            )
        }
        await gate.waitForArrivals(1)
        if isStopped {
            dropped.cancel()
        }
        if goes {
            await feed.letGoOfNewestLines()
        }
        await gate.letOneThrough()
        let told = try #require(await dropped.value)
        #expect((told.lines == nil) == isStopped)
        #expect(await (feed.wording?.sinceLook == nil) == goes, "nothing is kept once the page has gone")

        let asked = await asks.from.count
        let next = try await Day.newest(feed, lastLook: Self.look, since: source)
        let from = await asks.from
        try #require(from.indices.contains(asked) && from.count >= 2)
        #expect(from[asked] == (goes ? nil : from[1]))
        #expect(try await Day.said(next.lines) == Self.atOnce(activity))
    }

    // MARK: Another book

    /// One connection of an agent's session to an address, in as many books of the day as are asked for.
    private static func books(_ agent: Subject) throws -> ScriptedLedger {
        let seen = try Day.seen(1, by: agent, from: Day.at(9, 50), until: Day.at(9, 51))
        return ScriptedLedger((1 ... 9).map { edition in
            { _ in .onward(nil, in: NetworkDay.book(edition: edition), mark: 1, [seen]) }
        })
    }

    /// The store begins the day again without an erase, as after stored data was cleared, and the lines since the look
    /// are told of it before the day's own are. What the book before had need not be in this one, so none of it stays.
    @Test func `another book of the day takes the place of all that came since the look`() async throws {
        let agent = try LookedDay.subject("Claude Code", isAgent: true)
        let since = try ScriptedLedger((1 ... 2).map { place in
            let seen = try Day.seen(UInt8(place), by: agent, from: Day.at(9, 50), until: Day.at(9, 51))
            return { _ in .onward(nil, in: NetworkDay.book(edition: UInt64(place)), mark: 1, [seen]) }
        })
        let feed = Self.feed(.giving { position, moment in .onward(position, mark: 1, []).read(through: moment) })
        for place in 1 ... 2 {
            let newest = try await Day.newest(feed, lastLook: Self.look, since: .giving(since.inputs))
            #expect(Day.said(newest.lines).map(\.words) == ["Claude Code was connected to 203.0.113.\(place)."])
        }
        #expect(since.marks == [nil, 1], "the second was asked for what is new, and gave another book")
    }

    /// Only the agents' day says which session is treated as a browser's, and Activity's own read hears nothing of it.
    /// So what the Now page said of it stays while the store begins the day again, or the place would be back on
    /// Activity's page until Now is looked at again.
    @Test func `a session said to be a browser's has no place in the day's next book either`() async throws {
        let agent = try LookedDay.subject("Claude Code", isAgent: true)
        let feed = try Self.feed(.giving(Self.books(agent).inputs))
        #expect(try await ActivitySampledDayTests.read(feed).lines.first?.spoken.contains("203.0.113.1") == true)
        var agents = ActorsLedger(dayStart: AgentsDay.at(0, 0))
        try agents.apply(
            [Day.seen(1, by: agent, from: Day.at(9, 50), until: Day.at(9, 51))],
            treatedAsBrowsers: [#require(agent.session)]
        )
        let since = try DaySource.giving(Self.books(agent).inputs)
        for ledger in [agents, Day.agents] {
            for look in [nil, Self.look] {
                let newest = try await Day.newest(feed, lastLook: look, agents: ledger, since: since)
                #expect(Day.said(newest.lines).map(\.words) == ["Claude Code was online."])
            }
        }
        #expect(try await ActivitySampledDayTests.read(feed).lines.map(\.spoken) == ["Claude Code was online."])
    }

    /// The person erased the activity. Nothing is kept of the day before, and what the Now page asked for it no longer
    /// counts: a read that was out then gives nothing of it.
    @Test func `as the day begins again nothing is kept for the lines either`() async throws {
        let feed = try Day.feed(seenBy: .everything)
        let wording = try #require(feed.wording)
        _ = try await Day.newest(feed, lastLook: Self.look)
        #expect(await wording.sinceLook != nil)
        feed.dayBeganAgain()
        await feed.beginning?.value
        #expect(await wording.keepsNothing)
        let late = await wording.forNow(
            through: AgentsDay.now, lastLook: Self.look, agents: Day.agents, since: wording.source, of: 0
        )
        #expect(late.lines == nil && late.notice == .notRead)
        #expect(await wording.keepsNothing)
        #expect(try await Day.newest(feed, lastLook: Self.look).lines?.heading == .sinceYouLooked)
    }

    /// The erase comes while the lines since the look are being told. What was worded of the day by then is of the one
    /// before, and the read gives none of it.
    @Test func `a read that the erase came into gives nothing of the day before`() async throws {
        let activity = try ActivityDemoTests.activity()
        let (gate, day) = (Gate(), DaySource.sampleDay(activity))
        let source = DaySource.telling { position, moment in
            await gate.pass()
            return try await day.tell(from: position, at: moment)
        }
        let feed = Self.feed(day)
        let read = Task {
            await feed.newestLines(
                through: AgentsDay.now, lastLook: Self.look, agents: Day.agents, since: source, budget: Self.paused()
            )
        }
        await gate.waitForArrivals(1)
        feed.dayBeganAgain()
        await feed.beginning?.value
        await gate.letOneThrough()
        let told = await read.value
        #expect(told?.lines == nil && told?.newestNotable == nil && told?.notice == .notRead)
        #expect(await feed.wording?.keepsNothing == true)
    }

    /// The same day in another book, which a second read opens while the first waits for the lines since the look.
    /// What the first has worded of the day by then is of the book before.
    @Test(arguments: [false, true])
    func `a read that another book of the day came into gives nothing of the one before`(atLimit: Bool) async throws {
        let agent = try LookedDay.subject("Claude Code", isAgent: true)
        let lines = try DaySource.giving(Self.books(agent).inputs)
        let feed = try Self.feed(.giving(Self.books(agent).inputs))
        let wording = try #require(feed.wording)
        let (agents, budget) = (Day.agents, LookBudget())
        let source = DaySource.telling { position, moment in
            // Open the second book during the first read without waiting for a turn on the main actor.
            let second = await wording.forNow(through: moment, lastLook: nil, agents: agents, since: lines)
            #expect(second.lines?.entries.count == 1, "of the second book")
            budget.use(atLimit ? LookBudget.timeLimit : .zero)
            return try await lines.tell(from: position, at: moment)
        }
        let told = await feed.newestLines(
            through: AgentsDay.now, lastLook: Self.look, agents: agents, since: source, budget: budget
        )
        #expect(told?.lines == nil && told?.newestNotable == nil && told?.notice == .notRead)
    }

    // MARK: A day that cannot be told

    /// The agents' day was read and the lines' was not: the lines' own, or the day that they are told by since a look.
    /// The page says why in the words that Activity has, and nothing of agents that work, since it lists none. That
    /// nothing was online would be untrue, and the person has seen nothing: it is no look.
    @Test(arguments: DayToldPagesTests.closed, [false, true])
    func `a day that cannot be told says why, as Activity does`(
        row: DayToldPagesTests.Closed, isSinceLook: Bool
    ) async throws {
        let closed = DaySource.telling { position, moment in
            DayTelling(
                nothingReadOf: NetworkDay.book(), after: position, at: moment, because: row.why, .names(.exact)
            )
        }
        try await Self.expect("\(row.title) \(row.detail)", of: closed, isSinceLook: isSinceLook)
    }

    /// A source that says nothing, as one that was asked again meanwhile, or gives what goes on from nowhere.
    @Test(arguments: [false, true])
    func `a source that does not answer is a day that could not be read`(isSinceLook: Bool) async throws {
        let words = "Sight couldn't read today's connections. It tries again every minute."
        try await Self.expect(words, of: .telling { _, _ in throw CancellationError() }, isSinceLook: isSinceLook)
        let nowhere = LedgerPosition(book: NetworkDay.book(edition: 9), mark: 7)
        try await Self.expect(words, of: .giving { _, _ in .onward(nowhere, mark: 8, []) }, isSinceLook: isSinceLook)
    }

    private static func expect(_ words: String, of source: DaySource, isSinceLook: Bool) async throws {
        let (whole, look) = try (NowStage.sample(), NowLastLook(staysAt: look))
        let stage = NowStage(look: look, source: {
            NowFeed.Source(
                whole.agents,
                activity: isSinceLook ? whole.activity : Self.feed(source),
                sinceLook: isSinceLook ? source : whole.sinceLook,
                context: whole.context
            )
        })
        await stage.connect(.connected)
        await stage.show()
        #expect(stage.feed.page == NowPage(status: NowFeedTests.live, content: .unavailable(words)))
        let read = await whole.activity.newestLines(
            through: AgentsDay.now, lastLook: nil, agents: Day.agents, since: whole.sinceLook
        )
        #expect(read?.notice == nil && read?.lines != nil, "the sample day itself can be told")
    }

    /// Such a page is no look, and as the day can be told again it is told at the next read.
    @Test func `a day that could not be told is no look, and its lines are there once it can be`() async throws {
        let (sample, calls, look) = try (NowStage.sample(), Counter(), NowLastLook())
        let activity = try ActivityDemoTests.activity()
        let day = DaySource.sampleDay(activity)
        let failing = DaySource.telling { position, moment in
            calls.add()
            guard calls.value > 1 else { throw CancellationError() }
            return try await day.tell(from: position, at: moment)
        }
        let stage = NowStage(look: look, source: {
            NowFeed.Source(
                sample.agents, activity: Self.feed(failing), sinceLook: sample.sinceLook, context: sample.context
            )
        })
        await stage.show()
        #expect(stage.feed.page.content == .unavailable(
            "Sight couldn't read today's connections. It tries again every minute."
        ))
        stage.feed.setShown(false)
        #expect(look.moment == nil)
        await stage.show()
        await stage.turn(at: 60)
        #expect(try stage.day().lines?.heading == .earlierToday)
        stage.feed.setShown(false)
        #expect(look.moment != nil)
    }
}

extension NowSinceLookTests {
    /// Tests that stop at a gate control when time passes. Queueing for the main actor
    /// must not exhaust the look before the test can deliver its cancellation or reset.
    static func paused() -> LookBudget {
        let now = ContinuousClock.now
        return LookBudget(look, clock: .init(now: { now }, wait: { _ in await AgentsDay.untilCancelled() }))
    }

    /// Where each ask of a source went on from.
    actor Asks {
        private(set) var from: [LedgerPosition?] = []

        func note(_ position: LedgerPosition?) {
            from.append(position)
        }

        /// Whether each asked for the day from its start.
        var fromStart: [Bool] {
            from.map { $0 == nil }
        }
    }
}
