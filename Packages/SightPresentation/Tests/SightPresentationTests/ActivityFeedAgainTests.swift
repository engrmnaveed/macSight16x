// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// When Activity's day begins again (views.md §13.8, §15.4): at an erase and at midnight, when the feed is told or
/// finds it out, and whenever its source goes over to another book. Nothing of what was before is shown or kept, and
/// no line is given a number that another had.
@Suite(.hangCeiling)
@MainActor
struct ActivityFeedAgainTests {
    typealias Clock = ActivityFeedTests.Clock

    static let nextMidnight = NetworkDay.midnight.addingTimeInterval(86400)

    /// A feed of a source whose answers a test writes out.
    static func feed(
        of source: ScriptedLedger, clock: Clock = Clock(NetworkDay.now), limit: Gate? = nil
    ) -> ActivityFeed {
        ActivityFeed.of(.giving(source.inputs), limit: limit, now: { clock.now })
    }

    /// The lines as a person hears them, newest first.
    static func spoken(_ feed: ActivityFeed) throws -> [String] {
        try timeline(feed).lines.map(\.spoken)
    }

    static func timeline(_ feed: ActivityFeed) throws -> ActivityTimeline {
        guard case let .timeline(timeline) = feed.page else { throw ActivityFixtureFailure.otherPage }
        return timeline
    }

    /// Whether a line names a service.
    static func names(_ service: String, _ lines: [String]) -> Bool {
        lines.contains { $0.contains(service) }
    }

    // MARK: - Another book

    /// Books that have as many changes as the one before, more and fewer: how many there are says nothing of which
    /// they are.
    struct Another: Sendable, CustomTestStringConvertible {
        let changes: Int
        let book: LedgerBook

        var testDescription: String {
            "\(changes) changes, \(book)"
        }
    }

    nonisolated static let others = [1, 2, 3].flatMap { changes in
        [
            NetworkDay.book(erased: NetworkDay.midnight.addingTimeInterval(7200)),
            NetworkDay.book(edition: 2),
        ].map { Another(changes: changes, book: $0) }
    }

    /// A browser was named, or the person erased the activity: the store's day is another book, without the address
    /// that was cleared. The line that told of it goes with the read that finds the book, though no one told the feed,
    /// also where the new book has as many changes as the feed had been told, or more.
    @Test(arguments: others)
    func `another book leaves no line of the one before`(another: Another) async throws {
        let before = try [NetworkDay.connection(after: 60), NetworkDay.connection(after: 90, to: .anthropic)]
        let since = another.book.start.timeIntervalSince(NetworkDay.midnight)
        let after = try (0 ..< another.changes).map {
            try NetworkDay.connection(after: since + 60 + Double($0), to: .npm)
        }
        let source = ScriptedLedger([
            { .onward($0, mark: 2, before) },
            { _ in .onward(nil, in: another.book, mark: UInt64(after.count), after) },
            { .onward($0, mark: UInt64(after.count), []) },
        ])
        let feed = Self.feed(of: source)
        feed.setShown(true)
        await feed.settle()
        let first = try Self.spoken(feed)
        #expect(first.count == 2 && Self.names("GitHub", first) && Self.names("Anthropic", first))
        let numbers = try Self.timeline(feed).lines.map(\.id)
        feed.refresh()
        await feed.settle()
        let second = try Self.spoken(feed)
        #expect(second.count == 1 && Self.names("npm", second))
        #expect(try Set(Self.timeline(feed).lines.map(\.id)).isDisjoint(with: numbers))
        // The next read goes on in the new book.
        feed.refresh()
        await feed.settle()
        #expect(try Self.spoken(feed) == second)
        #expect(source.marks == [nil, 2, UInt64(after.count)])
    }

    /// The table's rows, and the sessions' starts among them, are of the book as its lines are.
    @Test func `the numbers of bursts and of events go on over books`() async throws {
        let starts = try ActivityFeedTests.activity().sessionStarts(through: NetworkDay.now)
        let input = try NetworkDay.connection(after: 60)
        let source = ScriptedLedger((1 ... 3).map { edition in
            { _ in .onward(nil, in: NetworkDay.book(edition: edition), mark: 1, [input]) }
        })
        let feed = ActivityFeed.of(
            .telling { position, moment in
                await DayTelling(
                    inputs: source.inputs(after: position, at: moment), begun: starts, coverage: .names(.exact)
                )
            },
            now: { NetworkDay.now }
        )
        feed.setShown(true)
        var seen: Set<ActivityLine.Identity> = []
        for depth in [Depth.glance, .detail, .glance] {
            feed.setDepth(depth)
            feed.refresh()
            await feed.settle()
            let timeline = try Self.timeline(feed)
            let ids = depth == .detail ? timeline.rows.map(\.id) : timeline.lines.map(\.id)
            #expect(ids.count == 1 + starts.count && Set(ids).count == ids.count)
            #expect(seen.isDisjoint(with: ids), "a number of the book before was given again")
            seen.formUnion(ids)
        }
    }

    // MARK: - An erase

    @Test func `while it can be seen, the page goes at once and the day is read from its start`() async throws {
        let feed = try Self.feed(of: NetworkFeedAgainTests.source())
        feed.setShown(true)
        await feed.settle()
        #expect(try Self.spoken(feed).count == 30)
        feed.dayBeganAgain()
        #expect(feed.page == nil, "before the new day is read, or even asked for")
        await feed.settle()
        let lines = try Self.spoken(feed)
        #expect(lines.count == 1 && Self.names("npm", lines))
    }

    @Test func `hidden, all that was kept of the day goes too, and nothing is read until it is shown`() async throws {
        let starts = try ActivityFeedTests.activity().sessionStarts(through: NetworkDay.now)
        let day = try NetworkDay.crowd(30) + [
            AgentsDay.gap(in: .connections, from: NetworkDay.at(1, 0), to: NetworkDay.at(2, 0)),
        ]
        let after = try NetworkDay.connection(after: 36060, to: .npm)
        let sinceErased = NetworkDay.book(erased: NetworkFeedAgainTests.erased)
        let source = ScriptedLedger([
            { .onward($0, mark: 1, day) }, { _ in .onward(nil, in: sinceErased, mark: 1, [after]) },
        ])
        let feed = ActivityFeed.of(
            .telling { position, moment in
                let inputs = await source.inputs(after: position, at: moment)
                return DayTelling(
                    inputs: inputs, begun: source.marks.count == 1 ? starts : [], coverage: .names(.exact)
                )
            },
            now: { NetworkDay.now }
        )
        feed.setShown(true)
        await feed.settle()
        let shown = try Self.timeline(feed)
        try #require(shown.gaps.count == 1 && shown.lines.count == 30 + starts.count && !starts.isEmpty)
        feed.setShown(false)
        let wording = try #require(feed.wording)
        #expect(feed.page != nil)
        #expect(await !wording.keepsNothing)
        feed.dayBeganAgain()
        #expect(feed.page == nil)
        await feed.beginning?.value
        #expect(await wording.keepsNothing, "no burst, no gap, no event and no word of the day before")
        #expect(feed.started == 1)
        feed.setShown(true)
        #expect(feed.page == nil)
        await feed.settle()
        #expect(try Self.spoken(feed).count == 1 && source.marks == [nil, nil])
    }

    /// A read that is out at an erase has what is being erased. It is told to stop, and its answer is not shown and not
    /// kept.
    @Test func `a read that is out is dropped, and its answer kept nowhere`() async throws {
        let source = try NetworkFeedAgainTests.source(holding: [1])
        let feed = Self.feed(of: source)
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        feed.dayBeganAgain()
        #expect(source.stopped.value == 1)
        await feed.settle()
        #expect(try Self.spoken(feed).count == 1)
        await source.gate.letOneThrough()
        await AgentsDay.waits { feed.finished == 2 }
        #expect(try Self.spoken(feed).count == 1 && source.marks == [nil, nil])
        feed.refresh()
        await feed.settle()
        #expect(try Self.spoken(feed).count == 1)
    }

    @Test func `the wording gives nothing of a day that is over`() async throws {
        let source = try NetworkFeedAgainTests.source(holding: [1])
        let wording = ActivityWording(source: .giving(source.inputs), context: ActivityFeedTests.context)
        async let late = wording.read(at: NetworkDay.now, depth: .glance)
        await source.gate.waitForArrivals(1)
        #expect(await wording.begin(1))
        await source.gate.letOneThrough()
        let answer = await late
        #expect(answer == nil)
        #expect(await wording.keepsNothing)
        #expect(await wording.read(at: NetworkDay.now, depth: .glance, of: 0) == nil)
        #expect(await wording.read(at: NetworkDay.now, depth: .glance, of: 1) != nil)
    }

    // MARK: - Midnight

    /// Nobody told the feed: the Mac was asleep, or the call is still to come. A read tells by itself.
    @Test func `shown the next morning, it begins with no page`() async throws {
        let clock = Clock(NetworkDay.at(22, 0))
        let source = try NetworkFeedAgainTests.source(
            holding: [2], thenIn: NetworkDay.book(midnight: Self.nextMidnight)
        )
        let feed = Self.feed(of: source, clock: clock)
        feed.setShown(true)
        await feed.settle()
        feed.setShown(false)
        clock.set(Self.nextMidnight.addingTimeInterval(7 * 3600))
        feed.setShown(true)
        #expect(feed.page == nil, "yesterday's lines are not what the morning begins with")
        await source.gate.waitForArrivals(1)
        #expect(feed.page == nil && source.marks == [nil, nil])
        await source.gate.letOneThrough()
        await feed.settle()
        #expect(try Self.spoken(feed).count == 1)
    }

    @Test func `the first tick after midnight does the same while it is shown`() async throws {
        let clock = Clock(NetworkDay.at(23, 59, 30))
        let source = try NetworkFeedAgainTests.source(thenIn: NetworkDay.book(midnight: Self.nextMidnight))
        let feed = Self.feed(of: source, clock: clock)
        feed.setShown(true)
        await feed.settle()
        clock.set(Self.nextMidnight.addingTimeInterval(90))
        feed.refresh()
        #expect(feed.page == nil)
        await feed.settle()
        #expect(try Self.spoken(feed).count == 1 && source.marks == [nil, nil])
    }

    @Test func `a closed page lets go without reading again and an absent source stays absent`() async throws {
        let feed = try Self.feed(of: NetworkFeedAgainTests.source())
        feed.setShown(true)
        await feed.settle()
        feed.close()
        feed.dayBeganAgain()
        #expect(feed.started == 1 && feed.page == nil)
        let unavailable = ActivityFeed.unavailable()
        let page = unavailable.page
        unavailable.setShown(true)
        unavailable.dayBeganAgain()
        #expect(unavailable.page == page && page != nil)
        #expect(unavailable.started == 0 && unavailable.published == 0)
    }
}

/// What a test that reads the timeline throws for another page.
enum ActivityFixtureFailure: Error {
    case otherPage
}
