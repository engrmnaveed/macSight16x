// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// No source can hold up the Network page (views.md §15.4): one that never answers, one that answers late, one whose
/// day is too heavy for one read, and one that gives what it was not asked for. The limit is a gate the test lets
/// through, so no test waits for time to pass; the suite's own limit ends a test that waits for what never comes.
@Suite(.hangCeiling)
@MainActor
struct NetworkFeedLimitTests {
    static let notRead = NetworkPage.unavailable(NetworkUnavailable(
        title: "Sight couldn't read today's connections.", detail: "It tries again every minute."
    ))

    /// Lets the limit of the read that is out pass, the `count`th one waited for.
    static func pass(_ limit: Gate, _ count: Int, of feed: NetworkFeed) async {
        await limit.waitForArrivals(count)
        await limit.letOneThrough()
        await feed.settleLimit()
    }

    @Test func `a source that never answers is given up, told to stop, and the page says so`() async throws {
        let input = try NetworkDay.connection(after: 60)
        let (source, limit) = (ScriptedLedger(holding: [1], [{ .onward($0, mark: 1, [input]) }]), Gate())
        let feed = NetworkDay.feed(limit: limit, source.inputs)
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        #expect(feed.page == nil && source.stopped.value == 0)
        await Self.pass(limit, 1, of: feed)
        #expect(feed.page == Self.notRead && source.stopped.value == 1 && feed.isShown)
        // The next tick asks again, and waits for nothing.
        feed.refresh()
        await feed.settle()
        #expect(try NetworkDay.amount("GitHub", in: feed.page) == "1.0 KB")
    }

    /// With a page shown, the rows go while nothing can be read, and come back as the rows they were. What the late
    /// answer brings is not counted.
    @Test func `after a read that did not answer, the rows come back with their numbers`() async throws {
        let inputs = try [60, 120].map { try NetworkDay.connection(after: $0) }
        let source = ScriptedLedger(holding: [2], [
            { .onward($0, mark: 1, [inputs[0]]) },
            { .onward($0, mark: 2, [inputs[1]]) },
        ])
        let limit = Gate()
        let feed = NetworkDay.feed(limit: limit, source.inputs)
        feed.setShown(true)
        await feed.settle()
        let ids = try NetworkDay.rows(feed.page).map(\.id)
        // The first read's own limit, called off when it was published, changes nothing when it passes.
        await Self.pass(limit, 1, of: feed)
        #expect(try NetworkDay.rows(feed.page).map(\.id) == ids)
        feed.refresh()
        await source.gate.waitForArrivals(1)
        await Self.pass(limit, 2, of: feed)
        #expect(feed.page == Self.notRead)
        await source.gate.letOneThrough()
        await AgentsDay.waits { feed.finished == 2 }
        #expect(feed.page == Self.notRead && feed.finished == 2)
        feed.refresh()
        await feed.settle()
        #expect(try NetworkDay.rows(feed.page).map(\.id) == ids)
        #expect(try NetworkDay.amount("GitHub", in: feed.page) == "2.0 KB")
        #expect(source.marks == [nil, 1, 1])
    }

    /// The source has as long for each part as it had for the first, so a day in many parts is never given up for how
    /// many there are: the first part's limit, called off as the part came, changes nothing when it passes. The second
    /// part does not come. The next read goes on from the one that did, so the day gets further with each read however
    /// heavy it is.
    @Test func `a day too heavy for one read is there after the next`() async throws {
        let inputs = try [60, 120, 180].map { try NetworkDay.connection(after: $0) }
        let source = ScriptedLedger(holding: [1, 2], [
            { .onward($0, mark: 1, [inputs[0]], hasMore: true) },
            { .onward($0, mark: 2, [inputs[1]], hasMore: true) },
            { .onward($0, mark: 2, [inputs[1]], hasMore: true) },
            { .onward($0, mark: 3, [inputs[2]]) },
        ])
        let limit = Gate()
        let feed = NetworkDay.feed(limit: limit, source.inputs)
        feed.setShown(true)
        let first = try #require(feed.limit)
        await limit.waitForArrivals(1)
        await source.gate.waitForArrivals(1)
        await source.gate.letOneThrough()
        await source.gate.waitForArrivals(2)
        await limit.waitForArrivals(2)
        #expect(first.isCancelled && feed.limit?.isCancelled == false)
        await limit.letOneThrough()
        await first.value
        #expect(feed.page == nil && source.stopped.value == 0)
        await Self.pass(limit, 2, of: feed)
        #expect(feed.page == Self.notRead, "a day read in part is never shown as the day")
        feed.refresh()
        await feed.settle()
        #expect(try NetworkDay.amount("GitHub", in: feed.page) == "3.0 KB")
        #expect(source.marks == [nil, 1, 1, 2])
    }

    /// Another book in the midst of a read has not brought the day further, however often one begins: the source has
    /// the time of the part it began at, and no more.
    @Test func `a source that begins one book after another is given up`() async throws {
        let source = ScriptedLedger(holding: [2, 5], (1 ... 5).map { edition in
            { _ in .onward(nil, in: NetworkDay.book(edition: edition), mark: 1, [], hasMore: true) }
        })
        let limit = Gate()
        let feed = NetworkDay.feed(limit: limit, source.inputs)
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        let second = try #require(feed.limit)
        await source.gate.letOneThrough()
        await source.gate.waitForArrivals(2)
        #expect(feed.limit == second && !second.isCancelled)
        await limit.waitForArrivals(2)
        await limit.letOneThrough()
        await limit.letOneThrough()
        await feed.settleLimit()
        #expect(feed.page == Self.notRead && source.stopped.value == 1)
    }

    @Test func `a source that gives what it was not asked for is said not to be read, at once`() async throws {
        let input = try NetworkDay.connection(after: 60)
        let elsewhere = LedgerInputs.onward(nil, mark: 7, []).position
        let source = ScriptedLedger([
            { _ in .onward(elsewhere, mark: 8, [input]) },
            { .onward($0, mark: 1, [input]) },
        ])
        let feed = NetworkDay.feed(source.inputs)
        feed.setShown(true)
        await feed.settle()
        #expect(feed.page == Self.notRead)
        feed.refresh()
        await feed.settle()
        #expect(try NetworkDay.amount("GitHub", in: feed.page) == "1.0 KB")
    }

    @Test func `shown again after a read that did not answer, it starts with no page`() async throws {
        let input = try NetworkDay.connection(after: 60)
        let (source, limit) = (ScriptedLedger(holding: [1], [{ .onward($0, mark: 1, [input]) }]), Gate())
        let feed = NetworkDay.feed(limit: limit, source.inputs)
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        await Self.pass(limit, 1, of: feed)
        feed.setShown(false)
        #expect(feed.page == Self.notRead, "hidden, it keeps the page it had")
        feed.setShown(true)
        #expect(feed.page == nil)
        await feed.settle()
        #expect(try NetworkDay.rows(feed.page).count == 1)
        // A page that was read is kept, and catches up.
        feed.setShown(false)
        feed.setShown(true)
        #expect(feed.page != nil)
    }

    /// Once a read has answered again the page is a page like any other: hidden and shown, it stands until the next.
    @Test func `read again after a read that did not answer, the page is kept while hidden`() async throws {
        let input = try NetworkDay.connection(after: 60)
        let (source, limit) = (ScriptedLedger(holding: [1], [{ .onward($0, mark: 1, [input]) }]), Gate())
        let feed = NetworkDay.feed(limit: limit, source.inputs)
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        await Self.pass(limit, 1, of: feed)
        feed.refresh()
        await feed.settle()
        let page = feed.page
        #expect(try NetworkDay.rows(page).count == 1)
        feed.setShown(false)
        feed.setShown(true)
        #expect(feed.page == page && feed.published == 2)
    }

    @Test func `hidden or closed, a limit that passes says nothing`() async {
        let (source, limit) = (ScriptedLedger(holding: [1, 2], [{ .onward($0, mark: 0, []) }]), Gate())
        let feed = NetworkDay.feed(limit: limit, source.inputs)
        for (index, leave) in [{ feed.setShown(false) }, { feed.close() }].enumerated() {
            feed.setShown(true)
            await source.gate.waitForArrivals(index + 1)
            await limit.waitForArrivals(index + 1)
            leave()
            await limit.letOneThrough()
            await feed.settleLimit()
            #expect(feed.page == nil && feed.published == 0)
        }
    }

    /// The next read comes a minute after the last: a read that takes longer over a part than its limit is given up
    /// before that, and one that comes in one part and takes less is never cut off by it.
    @Test func `the limit is under the minute between two reads`() {
        #expect(NetworkFeed.partLimit > .zero && NetworkFeed.partLimit < .seconds(60))
        #expect(ActivityFeed.partLimit == NetworkFeed.partLimit, "both pages read one source")
    }
}
