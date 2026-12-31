// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
@testable import SightFlows
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

@MainActor
@Suite(.hangCeiling)
struct LookLifetimeTests {
    private func replaying(_ seen: BurstGrouper.Input, _ id: SessionID, at replay: Gate, fresh: Bool) -> DaySource {
        let starts = Counter()
        return DaySource.telling(coverage: .looks) { position, moment in
            if position == nil {
                starts.add()
                if starts.value == 2 {
                    await replay.pass()
                }
            }
            let mark = BurstGrouper.Input.watermark(DemoActivity.watermark(at: moment))
            let first = starts.value == 1 && position == nil
            return DayTelling(
                inputs: LedgerInputs(
                    of: NetworkDay.book(edition: fresh ? UInt64(starts.value) : 1), after: position, mark: 1,
                    inputs: position == nil ? [seen, mark] : [mark], .looks
                ),
                begun: [], sessions: DaySessions(browsers: first ? [] : [id]), coverage: .looks, closed: nil,
                unreadable: 0
            )
        }
    }

    @Test(arguments: [true, false], [true, false])
    func `the lines survive a browser replay in either order`(extraFirst: Bool, fresh: Bool) async throws {
        let agent = try LookedDay.subject("Example", isAgent: true)
        let id = try #require(agent.session)
        let seen = try NetworkProgramsTests.connection(by: agent, isOpen: true)
        let (replay, extra) = (Gate(), Gate())
        let whole = replaying(seen, id, at: replay, fresh: fresh)
        let requests = Counter()
        let since = DaySource.telling(coverage: .looks) { position, _ in
            requests.add()
            if requests.value == 1 {
                await extra.pass()
            }
            return DayToldPagesTests.telling(after: position, mark: 1, position == nil ? [seen] : [], coverage: .looks)
        }.sharing(whole.browsers)
        let activity = NowSinceLookTests.feed(whole)
        let sample = try NowStage.sample()
        let stage = NowStage {
            NowFeed.Source(sample.agents, activity: activity, sinceLook: since, context: sample.context)
        }
        stage.feed.setShown(true)
        await extra.waitForArrivals(1)
        activity.setShown(true)
        await replay.waitForArrivals(1)
        #expect(whole.browsers.ids == [id])
        if extraFirst {
            await extra.letOneThrough()
            await stage.settle()
        }
        await replay.letOneThrough()
        await activity.settle()
        if !extraFirst {
            await extra.letOneThrough()
        }
        await stage.settle()
        #expect((try? stage.rows().isEmpty) == false)
        #expect(try ActivityFeedAgainTests.spoken(activity) == ["Example is online."])
        #expect((try? stage.lines().isEmpty) == false)
        #expect(!ActivityBrowserSessionTests.namesPlace((try? stage.lines()) ?? []))
        stage.feed.stopDay()
        activity.stopDay()
    }

    @Test(arguments: [false, true])
    func `the other window keeps its look until it closes`(closeSlow: Bool) async throws {
        let last = NowLastLook()
        last.showed(connectionsReadThrough: .known(NowSinceLookTests.look), at: AgentsDay.now)
        last.ended()
        let budget = last.budget
        let (one, two) = try (NowStage.sample(), NowStage.sample())
        let ready = NowStage(look: last) { one }
        await ready.show()
        let rows = try ready.rows()
        try #require(!rows.isEmpty && budget.measured.bytes > 0)
        let (blocked, deadline) = (Gate(), Gate())
        let parts = try NowSinceLookTests.inParts(ActivityDemoTests.activity(), of: 10)
        let slow = DaySource.telling { position, moment in
            if position != nil {
                await blocked.pass()
            }
            return try await parts.tell(from: position, at: moment)
        }
        let pending = NowStage(look: last, limit: deadline) {
            NowFeed.Source(two.agents, activity: two.activity, sinceLook: slow, context: two.context)
        }
        pending.feed.setShown(true)
        await blocked.waitForArrivals(1)
        await deadline.waitForArrivals(1)
        #expect(budget.measured.books.count == 2)
        let (first, second) = closeSlow ? (pending, ready) : (ready, pending)
        first.feed.close()
        await first.feed.lettingGo?.value
        await deadline.letOneThrough()
        await pending.feed.reads.limit?.value
        await blocked.letOneThrough()
        await pending.settle()
        #expect((try? second.rows()) == rows)
        #expect(((try? second.day().lines?.unavailable) == nil) == closeSlow)
        #expect(budget.exhausted != closeSlow)
        second.feed.close()
        await second.feed.lettingGo?.value
        await budget.discardBooks()
        let final = budget.measured
        #expect(final.running == 0 && final.books.isEmpty)
        #expect(final.source + final.bytes == 0)
    }

    @Test func `the agents have answered when the whole day misses its deadline`() async throws {
        let (blocked, deadline) = (Gate(), Gate())
        let whole = NowSinceLookTests.feed(.telling { _, _ in
            await blocked.pass()
            throw CancellationError()
        })
        let normal = try NowStage.sample()
        let stage = NowStage(limit: deadline) {
            NowFeed.Source(normal.agents, activity: whole, sinceLook: normal.sinceLook, context: normal.context)
        }
        stage.feed.setShown(true)
        await blocked.waitForArrivals(1)
        await deadline.waitForArrivals(1)
        await deadline.letOneThrough()
        await stage.feed.reads.limit?.value
        await blocked.letOneThrough()
        await stage.settle()
        #expect((try? stage.rows().isEmpty) == false)
        #expect((try? stage.day().lines?.unavailable) != nil)
        stage.feed.stopDay()
    }

    private struct History: FlowDayReads {
        let frame: FlowDayFrame
        func frame(ofDayFrom _: Date) async throws(FlowReadError) -> FlowDayFrame {
            frame
        }

        func day(
            from _: Date, after _: FlowDayPosition?, limit _: Int
        ) async throws(FlowReadError) -> FlowDayPart {
            FlowDayPart(
                page: FlowPage(records: [], runs: [:], unreadable: 0, revision: 1, isCut: false),
                position: .changed(revision: 1), hasMore: false, frame: frame
            )
        }
    }

    @Test func `the cursor is empty by the time its charge disappears`() async throws {
        let run = try FlowRun(
            capabilities: .sampling, started: NetworkDay.midnight, streamOffset: 0, offsetSettled: true
        )
        let id = FlowRunID(rawValue: 1)
        let progress = try FlowRunRecord(
            id: id, run: run, readThrough: AgentsDay.now, latestLook: AgentsDay.now, ended: nil
        )
        let history = History(frame: FlowDayFrame(
            runs: [progress], runsOfThisStart: [id], longestIntervals: [:], gaps: [], unreadable: 0,
            earliestRun: NetworkDay.midnight, sessions: FlowSessionPage(sessions: [], unreadable: 0, isCut: false),
            lastErased: nil, clockAhead: 0
        ))
        let start = NetworkDay.midnight
        let days = StoredDays(
            store: history, sources: [.sampling],
            names: DayNames(agents: [], browsers: BrowserList(bundlePaths: [], signatures: []))
        ) { _ in start }
        let cursor = days.source(browsers: BrowserSessions()) {
            ObserverState(.observing, since: nil, processesNotRead: .known(0))
        }
        let sample = try NowStage.sample()
        let stage = NowStage {
            NowFeed.Source(sample.agents, activity: sample.activity, sinceLook: cursor, context: sample.context)
        }
        let budget = stage.look.budget
        await stage.show()
        let charge = budget.measured.source
        #expect(charge > 0)
        #expect(await days.retainedBytes == charge)
        stage.feed.close()
        await stage.feed.lettingGo?.value
        #expect(await days.retainedBytes == 0)
        #expect(budget.measured.source == 0)
        _ = budget.take(inputs: LookBudget.inputLimit)
        await budget.discardBooks()
        #expect(await days.retainedBytes == 0)
    }
}
