// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// What the keeper of System's charts does between two rounds that the feed's own tests cannot hold still
/// (docs/engineering/views.md §11.4): a page gone while its charts are worked out, and an answer that no longer fits.
@Suite(.hangCeiling)
@MainActor
struct SystemChartKeeperTests {
    typealias World = SystemWorld

    /// The readings and tails of a round for the CPU detail at a range, as the feed makes them at the start.
    static func round(_ world: World, range: ChartRange) async -> (readings: SystemReadings, tails: SystemTails) {
        let readings = await SystemReadings(
            provider: world.provider,
            now: World.start,
            range: range,
            sources: SystemRoute.cpu.sources(at: .glance),
            capabilities: world.provider.capabilities(),
            watches: [:],
            lists: nil,
            showsPartPower: false
        )
        let tails = await SystemTails.hour(of: SystemRoute.cpu.lines, from: world.provider, now: World.start)
        return (readings, tails)
    }

    /// The page left while its charts are worked out, away from the main actor: the round is not published, and its
    /// charts are not kept for the page come to.
    @Test func `charts worked out for a page since left are not kept`() async {
        let world = await World.make()
        await world.record(from: -60)
        let (readings, tails) = await Self.round(world, range: .lastHour)
        let keeper = SystemChartKeeper()
        let round = Task {
            await keeper.bringUpToDate(readings, tails: tails, history: world.history, isDue: true, mustPublish: true)
        }
        // Both tasks wait for the main actor, which this test holds, in this order: the round begins, leaves it to work
        // the charts out, and needs it again after the page has gone.
        let leaving = Task { keeper.reset() }
        await leaving.value
        #expect(await round.value == false)
        #expect(keeper.lines(readings, tails: tails).isEmpty)
        #expect(keeper.areDue(range: .lastHour, now: World.start, history: world.history))
    }

    /// The store's answer for a day comes just before the person chooses a week: the week's charts do not take it.
    @Test func `an answer for another range is not drawn`() async throws {
        let store = FixtureHistory.known(0.4, through: History.base)
        let world = await World.make(history: .open(store))
        await world.record(from: -3599)
        let keeper = SystemChartKeeper()
        let deadline = world.deadline
        keeper.reader.wait = { await deadline.wait($0) }
        let answered = Signal()
        keeper.onAnswer = { answered.fire() }
        let (day, tails) = await Self.round(world, range: .last24Hours)
        let history = world.history
        #expect(await !keeper.bringUpToDate(day, tails: tails, history: history, isDue: true, mustPublish: false))
        await answered.wait()
        #expect(keeper.hasAnswer)
        await store.hold()
        let (week, _) = await Self.round(world, range: .last7Days)
        #expect(await keeper.bringUpToDate(week, tails: tails, history: history, isDue: true, mustPublish: true))
        let usage = try #require(keeper.lines(week, tails: tails)[.cpuUsage])
        #expect(usage.history.points.allSatisfy { $0.reading != .known(0.4) })
        await store.release()
        await answered.wait()
        #expect(await keeper.bringUpToDate(week, tails: tails, history: history, isDue: false, mustPublish: false))
        #expect(keeper.lines(week, tails: tails)[.cpuUsage]?.history.points.first?.reading == .known(0.4))
        #expect(keeper.storeReads == 2)
    }
}
