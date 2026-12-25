// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import Testing

/// The two pages that show a day whole, as these tests read them.
@MainActor
protocol DayFeed: AnyObject {
    var isRefreshing: Bool { get }
    var started: Int { get }
    var finished: Int { get }
    var published: Int { get }
    var limit: Task<Void, Never>? { get }
    func setShown(_ shown: Bool)
    func refresh()
    func dayHasNewData()
    func dayBeganAgain()
    func close()
    /// Returns once the last read asked for has ended.
    func settle() async
}

extension ActivityFeed: DayFeed {}
extension NetworkFeed: DayFeed {}

/// A page that is told of new data (views.md §13.8, §15.4), as the store's day tells it: it reads then and at no other
/// time, only while it can be seen, and a read that takes longer than the time between two calls is let finish.
@Suite(.hangCeiling)
@MainActor
struct DayNewDataTests {
    enum Page: CaseIterable, Sendable {
        case activity, network
    }

    /// A page's feed over a source whose answers a test writes out, told of new data unless it says otherwise.
    static func feed(
        _ page: Page, of source: ScriptedLedger, refresh: DayRefresh = .whenTold, limit: Gate? = nil
    ) -> any DayFeed {
        switch page {
        case .activity:
            ActivityFeed.of(.giving(source.inputs), refresh: refresh, limit: limit, now: { NetworkDay.now })
        case .network:
            NetworkDay.feed(of: .giving(source.inputs), refresh: refresh, limit: limit)
        }
    }

    /// A source that has a connection more each time it is asked.
    static func source(holding held: Set<Int> = []) throws -> ScriptedLedger {
        try ScriptedLedger(holding: held, (1 ... 6).map { number in
            let input = try NetworkDay.connection(after: Double(number) * 60)
            return { .onward($0, mark: UInt64(number), [input]) }
        })
    }

    /// Waits until so many reads have finished, and what comes of the last of them.
    static func finish(_ count: Int, _ feed: any DayFeed) async {
        await AgentsDay.waits { feed.finished >= count }
    }

    @Test(arguments: Page.allCases)
    func `told of new data it reads, and no minute tick is asked for`(page: Page) async throws {
        let source = try Self.source()
        let feed = Self.feed(page, of: source)
        feed.setShown(true)
        #expect(!feed.isRefreshing, "one clock, and it is not the view's")
        await Self.finish(1, feed)
        for reads in 2 ... 3 {
            feed.dayHasNewData()
            await Self.finish(reads, feed)
        }
        #expect(source.marks == [nil, 1, 2] && feed.started == 3 && feed.published == 3)
    }

    /// Demo mode's pages read each minute. That nothing tells them of new data is not theirs to know.
    @Test(arguments: Page.allCases)
    func `a page that reads each minute asks for the tick only while it can be seen`(page: Page) throws {
        let feed = try Self.feed(page, of: Self.source(), refresh: .everyMinute)
        #expect(!feed.isRefreshing)
        feed.setShown(true)
        #expect(feed.isRefreshing)
        feed.setShown(false)
        #expect(!feed.isRefreshing)
    }

    @Test(arguments: Page.allCases)
    func `hidden or closed it is told and reads nothing, and shown it catches up once`(page: Page) async throws {
        let source = try Self.source()
        let feed = Self.feed(page, of: source)
        feed.dayHasNewData()
        #expect(feed.started == 0)
        feed.setShown(true)
        await Self.finish(1, feed)
        feed.setShown(false)
        for _ in 0 ..< 3 {
            feed.dayHasNewData()
        }
        feed.setShown(true)
        await Self.finish(2, feed)
        #expect(source.marks == [nil, 1])
        feed.close()
        feed.dayHasNewData()
        #expect(feed.started == 2)
    }

    /// The store's first read of a long day can take longer than the time to the next call. If each call dropped the
    /// read that is out, the page would never come.
    @Test(arguments: Page.allCases)
    func `a read that is out is let finish, and one more follows however often it is told`(page: Page) async throws {
        let source = try Self.source(holding: [1, 2])
        let feed = Self.feed(page, of: source)
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        for _ in 0 ..< 3 {
            feed.dayHasNewData()
        }
        #expect(source.stopped.value == 0 && source.marks == [nil])
        await source.gate.letOneThrough()
        await source.gate.waitForArrivals(2)
        #expect(feed.published == 1, "what the first read brought is shown")
        await source.gate.letOneThrough()
        await Self.finish(2, feed)
        #expect(source.marks == [nil, 1] && source.stopped.value == 0)
        #expect(feed.started == 2 && feed.published == 2, "one read for the three calls")
    }

    /// What can happen to a page while a read of it is out.
    enum Turn: CaseIterable, Sendable {
        case hidden, shownAgain, closed, dayBeganAgain

        /// How many reads there are in all then.
        var reads: Int {
            switch self {
            case .hidden, .closed: 1
            case .shownAgain, .dayBeganAgain: 2
            }
        }

        @MainActor
        func take(_ feed: any DayFeed) {
            switch self {
            case .hidden: feed.setShown(false)
            case .shownAgain:
                feed.setShown(false)
                feed.setShown(true)
            case .closed: feed.close()
            case .dayBeganAgain: feed.dayBeganAgain()
            }
        }
    }

    /// New data that came while the page was still seen is taken in by the read that comes when it is seen again, or
    /// by the new day's own.
    @Test(arguments: Page.allCases, Turn.allCases)
    func `no read follows one that was dropped`(page: Page, turn: Turn) async throws {
        let source = try Self.source(holding: [1])
        let feed = Self.feed(page, of: source)
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        feed.dayHasNewData()
        turn.take(feed)
        await source.gate.letOneThrough()
        await Self.finish(turn.reads, feed)
        // One that followed would have been asked for by now.
        await feed.settle()
        #expect(feed.started == turn.reads && source.marks.count == turn.reads)
    }

    @Test(arguments: Page.allCases)
    func `a source that is given up is not asked again for the data that came meanwhile`(page: Page) async throws {
        let (source, limit) = try (Self.source(holding: [1]), Gate())
        let feed = Self.feed(page, of: source, limit: limit)
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        feed.dayHasNewData()
        let passing = try #require(feed.limit)
        await limit.waitForArrivals(1)
        await limit.letOneThrough()
        await passing.value
        await source.gate.letOneThrough()
        await Self.finish(1, feed)
        #expect(feed.started == 1 && feed.published == 1, "the page that says so")
        feed.dayHasNewData()
        await Self.finish(2, feed)
        #expect(source.marks == [nil, nil] && feed.published == 2)
    }
}
