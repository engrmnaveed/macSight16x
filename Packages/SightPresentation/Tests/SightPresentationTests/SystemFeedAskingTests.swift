// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// How often System's feed asks the store (docs/engineering/views.md §11.4): an answer is drawn and never the reason
/// to ask again, whatever the provider gives. A feed that breaks this has its page hidden at the twentieth read
/// (`endAsking(of:)`), so each of these tests ends by itself and fails by its counts.
@Suite(.hangCeiling)
@MainActor
struct SystemFeedAskingTests {
    typealias World = SystemWorld
    static let base = History.base

    @Test func `a battery first available after an answer has no start date until asked`() async throws {
        var table = SystemTable.laptop
        let battery = BatteryMetric.source
        let available = try #require(table[battery])
        table[battery] = .unavailable(.hardwareAbsent)
        let store = FixtureHistory.known(0.4, through: Self.base)
        let world = await World.make(table: table, history: .open(store), range: .day)
        await world.show()
        await store.hold()
        await world.feed.take(world.provider.set(available, of: battery))
        await world.feed.settle(awaitingHistory: false)
        await world.wakeup(at: 5, awaitingHistory: false)
        #expect(world.overview?.battery?.charge.note.recordedSince == nil)
        #expect(world.feed.storeReads == 2)
        await store.release()
        await world.feed.settle()
        await world.wakeup(at: 6)
        #expect(world.overview?.battery?.charge.history.points.first?.reading == .known(0.4))
        #expect(world.feed.storeReads == 2)
    }

    @Test func `an overdue read of other lines says nothing about a newly available battery`() async {
        var table = SystemTable.laptop
        let battery = BatteryMetric.source
        table[battery] = .unavailable(.hardwareAbsent)
        let store = FixtureHistory.known(0.4, through: Self.base)
        let world = await World.make(table: table, history: .open(store), range: .day)
        await store.hold()
        await world.show(awaitingHistory: false)
        await store.waitUntilHeld()
        await world.deadline.pass()
        await world.feed.settle()
        await world.feed.take(world.provider.set(SystemTable.battery, of: battery))
        await world.wakeup(at: 5, awaitingHistory: false)
        #expect(world.feed.storeReads == 2)
        #expect(world.overview?.cpu?.usage.note.missingHistory?.reason == .notRead)
        #expect(world.overview?.battery?.charge.note.missingHistory == nil)
        await store.release()
        await world.feed.settle()
        #expect(world.overview?.battery?.charge.history.points.first?.reading == .known(0.4))
    }

    /// The memory source first answers while the store is reading the other lines. The store has said nothing
    /// about memory yet. Draw the answer once, and ask about memory at the next wakeup.
    @Test func `a line missing from the answer gets its history at the next wakeup`() async throws {
        var table = SystemTable.laptop
        let memory = MemoryFacts.source
        let available = try #require(table[memory])
        table[memory] = .unavailable(.interfaceMissing)
        let store = FixtureHistory.known(0.4, through: Self.base)
        let world = await World.make(table: table, history: .open(store), range: .day)
        Self.endAsking(of: world)
        await world.record(from: -60)
        await store.hold()
        await world.show(awaitingHistory: false)
        await store.waitUntilHeld()
        await world.provider.set(available, of: memory)
        await store.release()
        await world.feed.settle()
        #expect(world.feed.storeReads == 1)
        #expect(world.overview?.cpu?.usage.history.points.first?.reading == .known(0.4))
        #expect(world.overview?.memory?.usage.note.recordedSince == nil)
        await world.wakeup(at: 1)
        #expect(world.feed.storeReads == 2)
        #expect(world.overview?.memory?.usage.history.points.first?.reading == .known(0.4))
        await world.wakeup(at: 2)
        #expect(world.feed.storeReads == 2)
    }

    /// Hides the page once the store has answered twenty reads: a feed that asks it at each answer would go on, and
    /// `settle()` would wait, without end.
    static func endAsking(of world: World) {
        let feed = world.feed
        let onAnswer = feed.charts.onAnswer
        feed.charts.onAnswer = { [weak feed] in
            if let feed, feed.storeReads >= 20 {
                feed.setPage(nil)
            } else {
                onAnswer()
            }
        }
    }

    /// A world over a store that answers, with five minutes recorded, so the hour needs the store as a day does.
    static func world(range: SystemRange) async -> World {
        let world = await World.make(history: .open(FixtureHistory.known(0.4, through: base)), range: range)
        endAsking(of: world)
        await world.record(from: -299)
        return world
    }

    /// A provider that never gives again the newest point it gave: every round finds that it dropped what was kept,
    /// and reads the hour again. The page asks the store once when shown and once at each wakeup, and each answer
    /// gives one model.
    @Test(arguments: [SystemRoute.overview, .cpu], [SystemRange.hour, .day])
    func `with a provider that never gives its newest point again, each answer ends its round`(
        page: SystemRoute,
        range: SystemRange
    ) async {
        let world = await Self.world(range: range)
        await world.provider.leaveOutPointsAsked()
        await world.show(page)
        #expect(world.feed.storeReads == 1)
        #expect(SystemFeedStoreTests.built(world) == 1)
        #expect(SystemFeedStoreTests.usage(world)?.history.points.first?.reading == .known(0.4))
        for second in 1 ... 3 {
            await world.wakeup(at: TimeInterval(second))
            #expect(world.feed.storeReads == 1 + second)
            #expect(SystemFeedStoreTests.built(world) == 1 + 2 * second)
        }
    }

    /// A battery that is gone, whose readings of the last minutes the sampler still holds: the hour's charts are worked
    /// out without it once, and then drawn on as ever, not worked out from the store again at every wakeup.
    @Test func `a source that can no longer read does not make the hour's charts due at every wakeup`() async {
        var world = await Self.world(range: .hour)
        await world.show()
        #expect(world.feed.storeReads == 1)
        world.stopped = [BatteryMetric.source: 0]
        await world.feed.take(world.provider.set(.unavailable(.hardwareAbsent), of: BatteryMetric.source))
        await world.feed.settle()
        for second in 1 ... 58 {
            await world.wakeup(at: TimeInterval(second))
        }
        #expect(world.feed.storeReads == 2)
        #expect(world.feed.chartsWorkedOut == 3)
        for second in 59 ... 65 {
            await world.wakeup(at: TimeInterval(second))
        }
        #expect(world.feed.storeReads == 3)
        #expect(world.feed.chartsWorkedOut == 5)
    }

    /// The answer comes during the first wakeup at which the store is to be asked again: that round draws it and does
    /// not ask, so the charts are due still, and the next wakeup asks.
    @Test func `charts that are due when an answer is drawn are asked for at the next wakeup`() async {
        let (world, store) = await SystemFeedStoreTests.world(range: .day)
        await SystemFeedStoreTests.showAnswered(world, by: store, duringWakeupAt: 59)
        #expect(world.feed.storeReads == 1)
        #expect(world.feed.overviewsBuilt == 1)
        await world.wakeup(at: 60)
        #expect(world.feed.storeReads == 2)
    }

    /// A test's time limit cancels the test, and can end it only if what it waits in ends then. The store is held until
    /// two minutes have passed, so that this test ends too when `settle()` does not.
    @Test func `waiting for the feed ends when the waiting task is cancelled`() async {
        let store = FixtureHistory.known(0.4, through: Self.base)
        await store.hold()
        let world = await World.make(history: .open(store), range: .day)
        await world.show(awaitingHistory: false)
        let waiting = Task {
            await world.feed.settle()
            return world.feed.isReadingStore
        }
        let release = Task {
            try? await Task.sleep(for: .seconds(120))
            await store.release()
        }
        // Both wait for the main actor, which this test holds, in this order: the wait has begun when it is cancelled.
        Task { waiting.cancel() }
        #expect(await waiting.value, "it ended with the store still reading")
        release.cancel()
        await release.value
        await world.feed.settle()
        #expect(!world.feed.isReadingStore)
    }
}
