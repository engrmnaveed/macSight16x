// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import SightUI
import Synchronization
import Testing

/// No source can hold up the Agents page (the lead's ruling on the feed's review; views.md §14.5): one that never
/// answers, one that answers late and one that stops when it is told to. The limit is a gate the test lets through, so
/// no test waits for time to pass; the suite's own limit ends a test that waits for what never comes.
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct AgentsFeedLimitTests {
    static let notRead = AgentsPage.unavailable(AgentsUnavailable(
        title: "Sight couldn't read what's running.", detail: "It tries again every minute."
    ))

    /// A source whose calls a test chooses: `held` ones wait at the gate, whatever they are told, and answer once let
    /// through; the others answer at once. It notes the calls that were told to stop while they waited.
    final class Source: Sendable {
        let gate = Gate()
        let stopped = Counter()
        private let count = Mutex(0)

        /// How many times it was asked.
        var calls: Int {
            count.withLock { $0 }
        }

        private func nextCall() -> Int {
            count.withLock { count in
                count += 1
                return count
            }
        }

        /// What a call gives: `answer`, or `late` for one that was held.
        func reading(
            held: Set<Int>,
            late: AgentsReading? = nil,
            _ answer: @escaping @Sendable (Date) -> AgentsReading
        ) -> @Sendable (Date) async -> AgentsReading {
            { [self] moment in
                guard held.contains(nextCall()) else { return answer(moment) }
                await withTaskCancellationHandler {
                    await gate.pass()
                } onCancel: {
                    stopped.add()
                }
                return late ?? answer(moment)
            }
        }
    }

    /// The numbers of a page's rows, in its order.
    static func ids(_ page: AgentsPage?) throws -> [AgentRow.Identity] {
        let list = try AgentsDay.list(page)
        return (list.agents + list.possibleAgents + list.bots).map(\.id)
    }

    // MARK: - A source that never answers

    @Test func `a source that never answers is given up, told to stop, and the page says so`() async throws {
        let agents = try AgentsDay.agents()
        let (source, limit) = (Source(), Gate())
        let feed = AgentsDay.feed(limit: limit, source.reading(held: [1]) { agents.reading(at: $0) })
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        await limit.waitForArrivals(1)
        #expect(feed.page == nil && source.stopped.value == 0)
        await limit.letOneThrough()
        await feed.settleLimit()
        #expect(feed.page == Self.notRead && source.stopped.value == 1 && feed.isShown)
        // The next tick asks again, and waits for nothing.
        feed.refresh()
        await feed.settle()
        #expect(try AgentsDay.list(feed.page).agents.count == 3)
        #expect(source.calls == 2)
    }

    /// With a page shown, the rows go while nothing can be read, and come back as the rows they were.
    @Test func `after a read that did not answer, the rows come back with their numbers and sessions`() async throws {
        let agents = try AgentsDay.agents()
        let (source, limit) = (Source(), Gate())
        let feed = AgentsDay.feed(limit: limit, source.reading(held: [2]) { agents.reading(at: $0) })
        feed.setShown(true)
        await feed.settle()
        let (ids, row) = try (Self.ids(feed.page), #require(AgentsDay.list(feed.page).agents.first))
        let session = try #require(feed.session(of: row.id))
        // The first read's own limit, called off when it was published, changes nothing when it passes.
        await limit.waitForArrivals(1)
        await limit.letOneThrough()
        await feed.settleLimit()
        #expect(try Self.ids(feed.page) == ids)
        feed.refresh()
        await source.gate.waitForArrivals(1)
        await limit.waitForArrivals(2)
        await limit.letOneThrough()
        await feed.settleLimit()
        #expect(feed.page == Self.notRead && feed.session(of: row.id) == nil)
        feed.refresh()
        await feed.settle()
        #expect(try Self.ids(feed.page) == ids && feed.session(of: row.id) == session)
    }

    @Test func `shown again after a read that did not answer, it starts with no page`() async throws {
        let agents = try AgentsDay.agents()
        let (source, limit) = (Source(), Gate())
        let feed = AgentsDay.feed(limit: limit, source.reading(held: [1]) { agents.reading(at: $0) })
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        await limit.waitForArrivals(1)
        await limit.letOneThrough()
        await feed.settleLimit()
        #expect(feed.page == Self.notRead)
        feed.setShown(false)
        #expect(feed.page == Self.notRead, "hidden, it keeps the page it had")
        feed.setShown(true)
        #expect(feed.page == nil)
        await feed.settle()
        #expect(try AgentsDay.list(feed.page).agents.count == 3)
        // A page that was read is kept, and catches up.
        feed.setShown(false)
        feed.setShown(true)
        #expect(feed.page != nil)
    }

    /// Only the last read counts: once one has answered, coming back does not start with no page.
    @Test func `shown again after a later read answered, it keeps that read's page`() async throws {
        let agents = try AgentsDay.agents()
        let (source, limit) = (Source(), Gate())
        let feed = AgentsDay.feed(limit: limit, source.reading(held: [1]) { agents.reading(at: $0) })
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        await limit.waitForArrivals(1)
        await limit.letOneThrough()
        await feed.settleLimit()
        #expect(feed.page == Self.notRead)
        feed.refresh()
        await feed.settle()
        let page = try #require(feed.page)
        #expect(try AgentsDay.list(page).agents.count == 3)
        feed.setShown(false)
        feed.setShown(true)
        #expect(feed.page == page)
    }

    /// The minute tick came once while the read was out: hiding tells the one that is out, and not only the last.
    @Test func `every read that is out is told to stop, and none is waited for`() async throws {
        let agents = try AgentsDay.agents()
        let source = Source()
        let feed = AgentsDay.feed(source.reading(held: [1, 2, 3]) { agents.reading(at: $0) })
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        feed.refresh()
        #expect(source.stopped.value == 1, "a later read tells the one before it")
        await source.gate.waitForArrivals(2)
        feed.setShown(false)
        #expect(source.stopped.value == 2, "hiding tells the one that is out")
        feed.setShown(true)
        await source.gate.waitForArrivals(3)
        feed.close()
        #expect(source.stopped.value == 3, "so does closing")
    }

    @Test func `hidden and shown again while a source never answers, the page comes`() async throws {
        let agents = try AgentsDay.agents()
        let source = Source()
        let feed = AgentsDay.feed(source.reading(held: [1]) { agents.reading(at: $0) })
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        for _ in 0 ..< 3 {
            feed.refresh()
            feed.setShown(false)
            feed.setShown(true)
        }
        await feed.settle()
        #expect(try AgentsDay.list(feed.page).agents.count == 3)
        #expect(source.calls == 2, "the reads dropped before they began never asked the source")
    }

    /// The network path's state is read under the same limit, and the source is then never asked.
    @Test func `a network path's state that never comes is given up as well`() async throws {
        let agents = try AgentsDay.agents()
        let (source, limit, network) = (Source(), Gate(), Gate())
        let connectivity = ActivityConnectivity { _ in
            await network.pass()
            return false
        }
        let feed = AgentsDay.feed(
            connectivity: connectivity, limit: limit, source.reading(held: []) { agents.reading(at: $0) }
        )
        feed.setShown(true)
        await network.waitForArrivals(1)
        await limit.waitForArrivals(1)
        await limit.letOneThrough()
        await feed.settleLimit()
        #expect(feed.page == Self.notRead)
        await network.letOneThrough()
        await feed.settle()
        #expect(source.calls == 0 && feed.started == 0 && feed.page == Self.notRead)
    }

    @Test func `hidden or closed, a limit that passes says nothing`() async throws {
        let agents = try AgentsDay.agents()
        let (source, limit) = (Source(), Gate())
        let feed = AgentsDay.feed(limit: limit, source.reading(held: [1, 2]) { agents.reading(at: $0) })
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

    /// The next read comes a minute after the last: a read that takes longer than its limit is given up before that,
    /// and one that takes less is never cut off by it.
    @Test func `the limit is under the minute between two reads`() {
        #expect(AgentsFeed.readLimit > .zero && AgentsFeed.readLimit < .seconds(60))
    }

    // MARK: - A source that answers late

    /// What a dropped read gives is no page, no row's number and no row's session: here it is an empty list, which is
    /// what a source told to stop may give (`AgentsSource`).
    @Test func `a late answer changes nothing of the page, its numbers or its sessions`() async throws {
        let agents = try AgentsDay.agents()
        let source = Source()
        let empty = AgentsDay.reading()
        let feed = AgentsDay.feed(source.reading(held: [2], late: empty) { agents.reading(at: $0) })
        feed.setShown(true)
        await feed.settle()
        let page = try #require(feed.page)
        let rows = try AgentsDay.list(page).agents
        feed.refresh()
        await source.gate.waitForArrivals(1)
        feed.refresh()
        await feed.settle()
        #expect(feed.page == page && feed.finished == 2)
        await source.gate.letOneThrough()
        await AgentsDay.waits { feed.finished == 3 }
        #expect(feed.page == page && feed.published == 1)
        #expect(rows.allSatisfy { feed.session(of: $0.id) != nil })
        feed.refresh()
        await feed.settle()
        #expect(feed.page == page, "every row is the row it was")
    }

    @Test func `an answer after the limit changes nothing, and one before it is the page`() async throws {
        let agents = try AgentsDay.agents()
        let (source, limit) = (Source(), Gate())
        let feed = AgentsDay.feed(limit: limit, source.reading(held: [1, 2]) { agents.reading(at: $0) })
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        await limit.waitForArrivals(1)
        await limit.letOneThrough()
        await feed.settleLimit()
        await source.gate.letOneThrough()
        await feed.settle()
        #expect(feed.finished == 1 && feed.page == Self.notRead)
        feed.refresh()
        await source.gate.waitForArrivals(2)
        await source.gate.letOneThrough()
        await feed.settle()
        #expect(try AgentsDay.list(feed.page).agents.count == 3)
    }
}
