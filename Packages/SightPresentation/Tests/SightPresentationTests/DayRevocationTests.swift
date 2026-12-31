// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

@Suite(.hangCeiling)
@MainActor
struct DayRevocationTests {
    typealias Detail = ActivityBrowserSessionTests

    @Test func `one telling withdraws places in other windows before Network replays`() async throws {
        let agent = try LookedDay.subject("Claude Code", isAgent: true)
        let plain = try Detail.source(of: agent, saying: [])
        let browser = try Detail.source(of: agent, saying: [#require(agent.session)])
        let (changed, gate) = (Counter(), Gate())
        let source = DaySource.telling(coverage: .looks) { position, moment in
            if changed.value > 0, position == nil {
                await gate.pass()
            }
            return try await (changed.value == 0 ? plain : browser).tell(from: position, at: moment)
        }
        let network = NetworkDay.feed(of: source)
        let hidden = NowSinceLookTests.feed(source)
        let detail = try await Detail.opened(hidden, at: .detail)
        #expect(Detail.namesPlace(detail))
        let sample = try NowStage.sample()
        let stage = NowStage(look: NowLastLook.controlled()) {
            NowFeed.Source(
                sample.agents, activity: NowSinceLookTests.feed(plain.sharing(source.browsers)), sinceLook: source,
                context: sample.context
            )
        }
        await stage.show()
        #expect(try Detail.namesPlace(stage.lines()))
        network.setShown(true)
        await network.settle()
        let row = try #require(NetworkDay.programs(network.page).rows.first)
        #expect(NetworkSpoken.program(row, isOpen: true).label.contains("203.0.113.1"))
        changed.add()
        network.refresh()
        await gate.waitForArrivals(1)
        #expect(network.page == nil)
        #expect(hidden.page == nil)
        #expect(!Detail.namesPlace((try? stage.lines()) ?? []))
        network.setShown(false)
        await gate.letOneThrough()
        await network.settle()
        #expect(network.page == nil)
        stage.feed.stopDay()
    }

    @Test func `the last telling at the input limit still hides the open detail and its address`() async throws {
        let agent = try LookedDay.subject("Example", isAgent: true)
        let id = try #require(agent.session)
        let feed = try NowSinceLookTests.feed(Detail.source(of: agent, saying: []))
        let before = try await ActivitySampledDayTests.read(feed, depth: .detail)
        #expect(Detail.namesPlace(before.rows.map(ActivityBrowserTests.words)))
        let budget = NowSinceLookTests.paused()
        #expect(budget.take(inputs: LookBudget.inputLimit - 2))
        let result = try await feed.newestLines(
            through: AgentsDay.now, lastLook: NowSinceLookTests.look, since: Detail.source(of: agent, saying: [id]),
            budget: budget
        )
        #expect(result == nil)
        #expect(feed.browsers?.ids.contains(id) == true)
        await feed.settle()
        if case let .timeline(page) = feed.page {
            #expect(!Detail.namesPlace(page.rows.map(ActivityBrowserTests.words)))
        }
        let kept = await feed.wording?.whole.bursts ?? []
        #expect(kept.allSatisfy { $0.destination == .ofBrowsersSession })
    }

    enum End: CaseIterable { case reset, stop, timeout }

    @Test(arguments: End.allCases)
    func `an unresponsive second part cannot keep the first part alive`(_ end: End) async throws {
        let day = try ActivityDemoTests.activity()
        let feed = NowSinceLookTests.feed(.sampleDay(day))
        let batch = NowSinceLookTests.inParts(day, of: 10)
        let timer = Pauses()
        let budget = LookBudget(NetworkDay.midnight, clock: .held(timer))
        let gate = Gate()
        let source = DaySource.telling { position, moment in
            if position != nil {
                await gate.pass()
            }
            return try await batch.tell(from: position, at: moment)
        }
        let wording = try #require(feed.wording)
        let pending = Task {
            await feed.newestLines(
                through: AgentsDay.now, lastLook: NetworkDay.midnight, since: source, budget: budget
            )
        }
        await gate.waitForArrivals(1)
        weak var previous = await wording.sinceLook
        #expect(await previous?.standing != nil)
        switch end {
        case .reset: feed.dayBeganAgain()
        case .stop: feed.stopDay()
        case .timeout:
            await timer.waitUntilAsked(1)
            #expect(await timer.asked == [.seconds(10)])
            await timer.endLast()
            #expect(await pending.value?.lines?.unavailable == "Sight saw too much activity to sum up here.")
        }
        await feed.beginning?.value
        #expect(await previous?.standing == nil)
        await gate.letOneThrough()
        let late = await pending.value
        #expect(late?.lines?.entries.isEmpty != false)
        #expect(await wording.sinceLook == nil)
        #expect(await previous?.standing == nil)
        previous = nil
    }

    @Test func `two windows cannot each spend seven hours of the same allowance`() async throws {
        let ordinary = try LookDay(heavy: false)
        let (source, budget) = (ordinary.source, LookBudget(clock: .held()))
        let first = NowSinceLookTests.feed(source)
        let second = NowSinceLookTests.feed(source)
        func read(_ feed: ActivityFeed) async -> NowActivity? {
            await feed.newestLines(
                through: ordinary.end, lastLook: ordinary.end.addingTimeInterval(-7 * 3600),
                since: source, budget: budget
            )
        }
        #expect(await read(first)?.lines?.entries.isEmpty == false)
        #expect(!budget.exhausted && budget.measured.bytes > LookBudget.byteLimit / 2)
        #expect(await read(second)?.lines?.unavailable != nil)
        #expect(budget.exhausted)
        #expect(await first.wording?.sinceLook?.standing == nil)
        #expect(await second.wording?.sinceLook?.standing == nil)
        #expect(await read(first)?.lines?.unavailable != nil)
    }

    @Test func `one reader finishing cannot end the other window's wait`() async {
        let (budget, waiting) = (NowSinceLookTests.paused(), Gate())
        let first = Task {
            await budget.read { await waiting.pass() }
        }
        await waiting.waitForArrivals(1)
        #expect(await budget.read { true } == true)
        #expect(budget.stopIfRunning())
        await waiting.letOneThrough()
        _ = await first.value
    }

    @Test func `the page deadline leaves the agent rows that have answered`() async throws {
        let sample = try NowStage.sample()
        let normal = NowStage { sample }
        await normal.show()
        let rows = try normal.rows()
        #expect(!rows.isEmpty)
        normal.feed.close()
        await normal.feed.lettingGo?.value
        let (hold, end) = (Gate(), Gate())
        let paused = DaySource.telling { _, _ in
            await hold.pass()
            throw CancellationError()
        }
        let stage = NowStage(look: NowLastLook(NowSinceLookTests.paused()), limit: end) {
            NowFeed.Source(sample.agents, activity: sample.activity, sinceLook: paused, context: sample.context)
        }
        stage.feed.setShown(true)
        await hold.waitForArrivals(1)
        await end.waitForArrivals(1)
        await end.letOneThrough()
        await stage.feed.reads.limit?.value
        await hold.letOneThrough()
        await stage.settle()
        #expect(try stage.day().lines?.unavailable != nil)
        #expect(try stage.rows() == rows)
        stage.feed.stopDay()
    }
}
