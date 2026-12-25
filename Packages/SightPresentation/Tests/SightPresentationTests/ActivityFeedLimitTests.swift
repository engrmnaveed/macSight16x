// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// No source can hold up the Activity page either (views.md §13.8): one that never answers, one that gives what it was
/// not asked for, and a day in many parts. The rules are the Network page's (`NetworkFeedLimitTests`), since both read
/// a day by `DayReads` and `DayKeeping`. The limit is a gate the test lets through, so no test waits for time to pass.
@Suite(.hangCeiling)
@MainActor
struct ActivityFeedLimitTests {
    static let notRead = ActivityPage.unavailable(
        "Sight couldn't read today's connections. It tries again every minute."
    )

    /// Lets the limit of the read that is out pass, the `count`th one waited for.
    static func pass(_ limit: Gate, _ count: Int, of feed: ActivityFeed) async throws {
        let passing = try #require(feed.limit)
        await limit.waitForArrivals(count)
        await limit.letOneThrough()
        await passing.value
    }

    @Test func `a source that never answers is given up, told to stop, and the page says so`() async throws {
        let input = try NetworkDay.connection(after: 60)
        let (source, limit) = (ScriptedLedger(holding: [1], [{ .onward($0, mark: 1, [input]) }]), Gate())
        let feed = ActivityFeedAgainTests.feed(of: source, limit: limit)
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        #expect(feed.page == nil && source.stopped.value == 0)
        try await Self.pass(limit, 1, of: feed)
        #expect(feed.page == Self.notRead && source.stopped.value == 1 && feed.isRefreshing)
        // The next tick asks again, and waits for nothing.
        feed.refresh()
        await feed.settle()
        #expect(try ActivityFeedAgainTests.spoken(feed).count == 1)
        await source.gate.letOneThrough()
    }

    @Test func `shown again after a read that did not answer, it starts with no page`() async throws {
        let input = try NetworkDay.connection(after: 60)
        let (source, limit) = (ScriptedLedger(holding: [1], [{ .onward($0, mark: 1, [input]) }]), Gate())
        let feed = ActivityFeedAgainTests.feed(of: source, limit: limit)
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        try await Self.pass(limit, 1, of: feed)
        feed.setShown(false)
        #expect(feed.page == Self.notRead, "hidden, it keeps the page it had")
        feed.setShown(true)
        #expect(feed.page == nil)
        await feed.settle()
        let page = feed.page
        #expect(try ActivityFeedAgainTests.spoken(feed).count == 1)
        // A page that was read is kept, and catches up.
        feed.setShown(false)
        feed.setShown(true)
        #expect(feed.page == page)
        await source.gate.letOneThrough()
    }

    /// Lines that were shown go while nothing can be read, and come back as the lines they were: the selection finds
    /// them. A part that came before the source stopped is not asked for again.
    @Test func `after a read that did not answer, the lines come back with their numbers`() async throws {
        let inputs = try [NetworkDay.connection(after: 60), NetworkDay.connection(after: 7200, to: .npm)]
        let source = ScriptedLedger(holding: [3], [
            { .onward($0, mark: 1, [inputs[0]]) },
            { .onward($0, mark: 2, [inputs[1]], hasMore: true) },
            { .onward($0, mark: 2, []) },
        ])
        let limit = Gate()
        let feed = ActivityFeedAgainTests.feed(of: source, limit: limit)
        feed.setShown(true)
        await feed.settle()
        let ids = try ActivityFeedAgainTests.timeline(feed).lines.map(\.id)
        await limit.waitForArrivals(1)
        await limit.letOneThrough()
        feed.refresh()
        await source.gate.waitForArrivals(1)
        await limit.waitForArrivals(3)
        await limit.letOneThrough()
        try await Self.pass(limit, 3, of: feed)
        #expect(feed.page == Self.notRead)
        feed.refresh()
        await feed.settle()
        #expect(try ActivityFeedAgainTests.timeline(feed).lines.map(\.id).suffix(1) == ids[...])
        #expect(try ActivityFeedAgainTests.spoken(feed).count == 2)
        #expect(source.marks == [nil, 1, 2, 2])
        await source.gate.letOneThrough()
    }

    @Test func `a source that gives what it was not asked for is said not to be read, at once`() async throws {
        let input = try NetworkDay.connection(after: 60)
        let elsewhere = LedgerInputs.onward(nil, mark: 7, []).position
        let source = ScriptedLedger([
            { _ in .onward(elsewhere, mark: 8, [input]) },
            { .onward($0, mark: 1, [input]) },
        ])
        let feed = ActivityFeedAgainTests.feed(of: source)
        feed.setShown(true)
        await feed.settle()
        #expect(feed.page == Self.notRead)
        feed.refresh()
        await feed.settle()
        #expect(try ActivityFeedAgainTests.spoken(feed).count == 1)
    }

    /// The day is read to its end before there is a page, however many parts it comes in.
    @Test func `a day that comes in parts is one timeline`() async throws {
        let parts = try [NetworkDay.Site.gitHub, .npm, .anthropic].enumerated().map { place, site in
            try NetworkDay.connection(after: 3600 * Double(place + 1), to: site)
        }
        let source = ScriptedLedger([
            { .onward($0, mark: 1, [parts[0]], hasMore: true) },
            { .onward($0, mark: 2, [parts[1]], hasMore: true) },
            { .onward($0, mark: 3, [parts[2]]) },
        ])
        let feed = ActivityFeedAgainTests.feed(of: source)
        feed.setShown(true)
        await feed.settle()
        #expect(try ActivityFeedAgainTests.spoken(feed).count == 3 && feed.published == 1)
        #expect(source.marks == [nil, 1, 2])
    }
}
