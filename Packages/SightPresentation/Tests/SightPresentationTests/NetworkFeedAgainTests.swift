// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// When the day begins again, at an erase and at midnight (views.md §15.4): the page and the ledger go at once, seen or
/// not, and nothing of what was before is shown, brought out by "Show all" or kept.
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct NetworkFeedAgainTests {
    typealias Clock = ActivityFeedTests.Clock

    static let erased = NetworkDay.at(10, 0)
    static let nextMidnight = NetworkDay.midnight.addingTimeInterval(86400)

    /// A source that gives thirty services until the day begins again, and then a book with one connection to npm.
    static func source(
        holding held: Set<Int> = [], thenIn book: LedgerBook = NetworkDay.book(erased: erased)
    ) throws -> ScriptedLedger {
        let before = try NetworkDay.crowd(30)
        let after = try NetworkDay.connection(
            after: book.start.timeIntervalSince(NetworkDay.midnight) + 60, to: .npm
        )
        return ScriptedLedger(holding: held, [
            { .onward($0, mark: 1, before) },
            { _ in LedgerInputs(book: book, mark: 1, inputs: [after], coverage: .exact) },
        ])
    }

    static func services(_ feed: NetworkFeed) throws -> [String?] {
        try NetworkDay.rows(feed.page).map { NetworkRowMappingTests.drawn($0.title) }
    }

    // MARK: - An erase

    @Test func `while it can be seen, the page goes at once and the day is read from its start`() async throws {
        let source = try Self.source()
        let feed = NetworkDay.feed(source.inputs)
        feed.setShown(true)
        await feed.settle()
        #expect(try Self.services(feed).count == 12)
        feed.dayBeganAgain()
        #expect(feed.page == nil, "before the new day is read, or even asked for")
        await feed.settle()
        #expect(try Self.services(feed) == ["npm"])
        #expect(source.marks == [nil, nil], "asked for from its start, not from where it was")
    }

    /// The window can be minimized or covered at an erase, or another section shown.
    @Test func `hidden, the page and the ledger go too, and nothing is read until it is shown`() async throws {
        let source = try Self.source()
        let feed = NetworkDay.feed(source.inputs)
        feed.setShown(true)
        await feed.settle()
        feed.setShown(false)
        let keeper = try #require(feed.keeper)
        #expect(feed.page != nil)
        #expect(await !keeper.keepsNothing)
        feed.dayBeganAgain()
        #expect(feed.page == nil)
        await feed.beginning?.value
        #expect(await keeper.keepsNothing, "no ledger, no row and no place of the day before")
        #expect(feed.started == 1)
        feed.setShown(true)
        #expect(feed.page == nil)
        await feed.settle()
        #expect(try Self.services(feed) == ["npm"] && source.marks == [nil, nil])
    }

    /// Neither pressing "Show all" nor choosing another section makes a page of what is gone, in whatever order the
    /// keeper comes to them.
    @Test func `neither Show all nor folding brings the day before back`() async throws {
        let source = try Self.source()
        let feed = NetworkDay.feed(source.inputs)
        feed.setShown(true)
        await feed.settle()
        feed.showAll()
        await feed.settleRemake()
        #expect(try Self.services(feed).count == 30)
        // Folded just before, so that a page of the day before is being made as it ends, and again just after.
        feed.fold()
        let before = feed.remaking
        feed.setShown(false)
        feed.dayBeganAgain()
        await before?.value
        #expect(feed.page == nil)
        feed.showAll()
        feed.fold()
        await feed.settleRemake()
        #expect(feed.page == nil && source.marks == [nil])
    }

    /// The same while the list is open, and folded only after the day began again: the page asked for is the new day's,
    /// which has none.
    @Test func `folded after the day began again, there is no page to make`() async throws {
        let feed = try NetworkDay.feed(Self.source().inputs)
        feed.setShown(true)
        await feed.settle()
        feed.showAll()
        await feed.settleRemake()
        feed.setShown(false)
        feed.dayBeganAgain()
        feed.fold()
        await feed.settleRemake()
        #expect(feed.page == nil && feed.published == 3)
    }

    /// A read that is out at an erase has what is being erased. It is told to stop, and its answer is not shown and not
    /// kept, though the new day has nothing yet to tell it from.
    @Test func `a read that is out is dropped, and its answer kept nowhere`() async throws {
        let source = try Self.source(holding: [1])
        let feed = NetworkDay.feed(source.inputs)
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        let before = feed.reading
        feed.dayBeganAgain()
        #expect(source.stopped.value == 1)
        await feed.settle()
        #expect(try Self.services(feed) == ["npm"])
        await source.gate.letOneThrough()
        await before?.value
        #expect(try Self.services(feed) == ["npm"] && source.marks == [nil, nil])
        feed.showAll()
        feed.refresh()
        await feed.settle()
        #expect(try Self.services(feed) == ["npm"])
    }

    /// The keeper itself refuses it, whether or not anyone told the read to stop.
    @Test func `the keeper gives nothing of a day that is over`() async throws {
        let source = try Self.source(holding: [1])
        let keeper = NetworkDay.keeper(source.inputs)
        async let late = keeper.read(at: NetworkDay.now)
        await source.gate.waitForArrivals(1)
        #expect(await keeper.begin(1))
        await source.gate.letOneThrough()
        let answer = await late
        #expect(answer == nil)
        #expect(await keeper.keepsNothing)
        #expect(await keeper.read(at: NetworkDay.now, of: 1) != nil)
        #expect(await keeper.page(isOpen: true, of: 0) == nil)
        #expect(await keeper.read(at: NetworkDay.now, of: 0) == nil)
        #expect(await !keeper.begin(0), "a day that is over is not gone back to")
        #expect(await keeper.page(isOpen: true, of: 1) != nil)
    }

    /// The rows of another day are other rows: a number that stood for a place never stands for another.
    @Test func `the new day's rows have numbers of their own`() async throws {
        let feed = try NetworkDay.feed(Self.source().inputs)
        feed.setShown(true)
        await feed.settle()
        let before = try Set(NetworkDay.rows(feed.page).map(\.id))
        feed.dayBeganAgain()
        await feed.settle()
        let after = try Set(NetworkDay.rows(feed.page).map(\.id))
        #expect(before.count == 12 && after.count == 1 && after.isDisjoint(with: before))
    }

    // MARK: - Midnight

    /// Nobody told the feed: the Mac was asleep, or the call is still to come. A read tells by itself.
    @Test func `shown the next morning, it begins with no page`() async throws {
        let clock = Clock(NetworkDay.at(22, 0))
        let source = try Self.source(holding: [2], thenIn: NetworkDay.book(midnight: Self.nextMidnight))
        let feed = NetworkDay.feed(clock: clock, source.inputs)
        feed.setShown(true)
        await feed.settle()
        #expect(try Self.services(feed).count == 12)
        feed.setShown(false)
        clock.set(Self.nextMidnight.addingTimeInterval(7 * 3600))
        feed.setShown(true)
        #expect(feed.page == nil, "yesterday's list is not what the morning begins with")
        await source.gate.waitForArrivals(1)
        #expect(feed.page == nil && source.marks == [nil, nil])
        await source.gate.letOneThrough()
        await feed.settle()
        #expect(try Self.services(feed) == ["npm"])
    }

    @Test func `the first tick after midnight does the same while it is shown`() async throws {
        let clock = Clock(NetworkDay.at(23, 59, 30))
        let source = try Self.source(thenIn: NetworkDay.book(midnight: Self.nextMidnight))
        let feed = NetworkDay.feed(clock: clock, source.inputs)
        feed.setShown(true)
        await feed.settle()
        clock.set(Self.nextMidnight.addingTimeInterval(90))
        feed.refresh()
        #expect(feed.page == nil)
        await feed.settle()
        #expect(try Self.services(feed) == ["npm"] && source.marks == [nil, nil])
    }

    /// The same day, from its first minute to its last, is gone on with.
    @Test func `later on the same day the page stands`() async {
        let clock = Clock(NetworkDay.at(0, 0, 1))
        let feed = NetworkDay.feed(clock: clock) { .onward($0, mark: 1, []).read(through: $1) }
        feed.setShown(true)
        await feed.settle()
        for moment in [NetworkDay.at(12, 0), NetworkDay.at(23, 59, 59), NetworkDay.at(6, 0)] {
            clock.set(moment)
            feed.setShown(false)
            feed.setShown(true)
            #expect(feed.page != nil, "\(moment)")
            await feed.settle()
        }
        #expect(feed.beginning == nil && feed.published == 1)
    }

    // MARK: - What stays, and what cannot begin again

    /// "Show all" is the window's: it holds until another section is chosen or the window closes, also past midnight.
    @Test func `an open list is open on the new day`() async throws {
        let inputs = try NetworkDay.crowd(30)
        let feed = NetworkDay.feed { position, moment in
            LedgerInputs.onward(position, mark: 1, position == nil ? inputs : []).read(through: moment)
        }
        feed.setShown(true)
        await feed.settle()
        feed.showAll()
        await feed.settleRemake()
        feed.dayBeganAgain()
        await feed.settle()
        #expect(try Self.services(feed).count == 30)
        feed.fold()
        await feed.settleRemake()
        #expect(try Self.services(feed).count == 12)
    }

    /// After a read that did not answer the page says so. The new day begins with none.
    @Test func `a day that could not be read is over too`() async throws {
        let limit = Gate()
        let source = try Self.source(holding: [1])
        let feed = NetworkDay.feed(limit: limit, source.inputs)
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        await limit.waitForArrivals(1)
        await limit.letOneThrough()
        await feed.settleLimit()
        #expect(feed.page == .unavailable(NetworkUnavailable(.notRead)))
        feed.setShown(false)
        feed.dayBeganAgain()
        #expect(feed.page == nil)
        await source.gate.letOneThrough()
    }

    @Test func `closed, or with no source, nothing begins again`() async throws {
        let feed = try NetworkDay.feed(Self.source().inputs)
        feed.setShown(true)
        await feed.settle()
        feed.close()
        feed.dayBeganAgain()
        #expect(feed.started == 1 && feed.beginning == nil)
        let unavailable = NetworkFeed.unavailable()
        unavailable.setShown(true)
        unavailable.dayBeganAgain()
        #expect(unavailable.page == .unavailable(NetworkUnavailable(.notVisibleYet)))
        #expect(unavailable.started == 0 && unavailable.published == 0)
    }

    // MARK: - The minute tick

    /// The view ticks once a minute while the feed says so: while Network can be seen, whatever the page, since one
    /// that could not be read may be read a minute later, and never with no source.
    @Test func `the view is asked to tick only while Network can be seen and can be read`() async throws {
        let feed = try NetworkDay.feed(Self.source().inputs)
        #expect(!feed.isRefreshing)
        feed.setShown(true)
        #expect(feed.isRefreshing)
        await feed.settle()
        feed.setShown(false)
        #expect(!feed.isRefreshing)
        feed.setShown(true)
        feed.close()
        #expect(!feed.isRefreshing)
        let unavailable = NetworkFeed.unavailable()
        unavailable.setShown(true)
        #expect(!unavailable.isRefreshing, "nothing ticks for a page that no read can change")
    }
}
