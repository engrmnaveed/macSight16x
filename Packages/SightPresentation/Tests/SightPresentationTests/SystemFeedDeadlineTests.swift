// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// System's feed with a store read that never returns (docs/engineering/views.md §11.4): what the charts say once its
/// deadline has passed, what goes on meanwhile, what a late answer does, and that a closed feed is let go of. The test
/// holds the read and passes the deadline, so nothing here depends on a clock.
@Suite(.hangCeiling)
@MainActor
struct SystemFeedDeadlineTests {
    typealias World = SystemWorld
    typealias Store = SystemFeedStoreTests

    /// What the charts say after a failed read, with the sampler's whole hour to draw.
    static let notRead = MissingHistory(reason: .notRead, shown: .lastHour)

    /// Every line of the page shown.
    static func lines(_ world: World) -> [SystemMetricLine] {
        if let detail = world.detail {
            return CPUDetailFeedTests.lines(of: detail)
        }
        return [
            world.overview?.cpu?.usage, world.overview?.memory?.usage, world.overview?.network?.received,
            world.overview?.network?.sent, world.overview?.disk?.read, world.overview?.disk?.write,
            world.overview?.battery?.charge,
        ].compactMap(\.self)
    }

    /// Whether every line of the page shown says history could not be read, and draws the sampler's hour.
    static func saysNotRead(_ world: World) -> Bool {
        let lines = lines(world)
        let hour = History.base.addingTimeInterval(-3600)
        return !lines.isEmpty && lines.allSatisfy { line in
            line.note.missingHistory == notRead && !line.history.points.isEmpty
                && line.history.points.allSatisfy { $0.time >= hour }
        }
    }

    /// A world whose first read of the store is held and overdue, its page shown.
    static func overdue(
        _ page: SystemRoute = .overview,
        range: SystemRange = .day
    ) async -> (world: World, store: FixtureHistory) {
        let (world, store) = await Store.world(range: range)
        await store.hold()
        await world.show(page, awaitingHistory: false)
        await store.waitUntilHeld()
        await world.deadline.pass()
        await world.feed.settle()
        return (world, store)
    }

    // MARK: - The deadline

    @Test(arguments: [false, true], [-90.0, 1801])
    func `the waking deadline publishes despite a wall clock jump`(opening: Bool, jump: Double) async throws {
        let store = FixtureHistory.known(0.4, through: History.base)
        await store.hold()
        let world = await World.make(history: opening ? .opening : .open(store), range: .day)
        await world.record(from: -60)
        await world.show(.cpu, awaitingHistory: false)
        let deadline = try #require(world.feed.charts.reader.tasks.last)
        world.clock.set(World.start.addingTimeInterval(jump))
        await world.deadline.pass()
        await deadline.value
        await world.feed.settle(awaitingHistory: false)
        #expect(world.detail?.now == world.clock.now)
        #expect(world.detail?.usage.note.missingHistory?.reason == (opening ? .notOpen : .notRead))
        #expect(world.feed.storeReads == (opening ? 0 : 1))
        #expect(await world.deadline.lengths == [.seconds(10)])
        world.feed.close()
        await store.release()
    }

    /// No wakeup or change of the handle is needed to say that opening took too long. Opening later still works.
    @Test func `a month says when the store never finishes opening`() async throws {
        let world = await World.make(history: .opening, range: .month)
        await world.record(from: -3599)
        await world.show()
        #expect(Store.usage(world)?.note == ChartNote.none)
        let waiting = try #require(world.feed.charts.reader.tasks.last)
        world.feed.refresh()
        await world.feed.settle()
        #expect(!waiting.isCancelled)
        await world.deadline.pass()
        await waiting.value
        await world.feed.settle()
        let missing = MissingHistory(reason: .notOpen, shown: .lastHour)
        #expect(Store.usage(world)?.note.missingHistory == missing)
        #expect(world.feed.storeReads == 0)
        #expect(await world.deadline.lengths == [SystemHistoryReader.patience])
        await world.wakeup(at: 60)
        #expect(Store.usage(world)?.note.missingHistory?.reason == .notOpen)
        world.history.open(FixtureHistory.known(0.4, through: History.base))
        await world.wakeup(at: 61)
        #expect(Store.usage(world)?.note.missingHistory == nil)
        #expect(Store.usage(world)?.history.points.first?.reading == .known(0.4))
    }

    /// The ticket's check: with a read that never returns, the figures change at each wakeup, the charts say nothing of
    /// their history until the deadline, and that it could not be read from then on.
    @Test(arguments: [SystemRoute.overview, .cpu], [SystemRange.day, .week, .month])
    func `a read that never returns: the charts say so at the deadline, and the figures keep changing`(
        page: SystemRoute,
        range: SystemRange
    ) async {
        let (world, store) = await Store.world(range: range)
        await store.hold()
        await world.show(page, awaitingHistory: false)
        for second in 1 ... 5 {
            await world.wakeup(at: TimeInterval(second), awaitingHistory: false)
            #expect(Store.headline(world) == .value(0.23 + Double(second) / 1000), "\(second) s")
            #expect(Self.lines(world).allSatisfy { $0.note == ChartNote.none })
        }
        #expect(world.feed.isReadingStore)
        await world.deadline.pass()
        await world.feed.settle()
        #expect(Self.saysNotRead(world))
        #expect(Store.built(world) == 6, "the deadline publishes without a wakeup, once")
        for second in 6 ... 10 {
            await world.wakeup(at: TimeInterval(second))
            #expect(Store.headline(world) == .value(0.23 + Double(second) / 1000), "\(second) s")
            #expect(Self.saysNotRead(world))
        }
        #expect(await world.deadline.lengths == [DayReads.partLimit])
        #expect(await store.reads.isEmpty, "the read has not returned")
        await store.release()
    }

    /// Minutes with the same read stuck: the charts are worked out again at each, and at the view's refresh, so their
    /// notes stay fresh, and no second read is started.
    @Test func `while a read is overdue the charts stay fresh and no second read starts`() async {
        let (world, store) = await Self.overdue()
        for minute in 1 ... 3 {
            let workedOut = world.feed.chartsWorkedOut
            await world.wakeup(at: TimeInterval(60 * minute))
            #expect(world.feed.chartsWorkedOut == workedOut + 1)
            #expect(Self.saysNotRead(world))
            let built = world.feed.overviewsBuilt
            world.clock.set(World.start.addingTimeInterval(TimeInterval(60 * minute + 1)))
            world.feed.refresh()
            await world.feed.settle()
            #expect(world.feed.overviewsBuilt == built + 1, "a refresh is not put off for a read that is overdue")
            #expect(world.overview?.now == world.clock.closure())
            #expect(Self.saysNotRead(world))
        }
        #expect(world.feed.storeReads == 1)
        await store.release()
    }

    /// The minute's read stuck after one that answered: the chart had its range whole, and says at the deadline that
    /// history could not be read, as it would after a read that failed.
    @Test func `a later read that never returns is said too`() async {
        let (world, store) = await Store.world(range: .day)
        await world.show()
        await store.hold()
        await world.wakeup(at: 60, awaitingHistory: false)
        #expect(Store.usage(world)?.note == ChartNote.none)
        await world.deadline.pass(ofRead: 2)
        await world.feed.settle()
        #expect(Self.saysNotRead(world))
        #expect(world.feed.storeReads == 2)
        await store.release()
    }

    /// The first hour after a launch, whose early minutes only the store has: at the deadline the chart says since when
    /// it has read.
    @Test func `soon after a launch the chart says since when it shows what was read`() async {
        let (world, store) = await Store.world(range: .hour, from: -299)
        await store.hold()
        await world.show(awaitingHistory: false)
        await world.deadline.pass()
        await world.feed.settle()
        let since = MissingHistory.Shown.since(History.base.addingTimeInterval(-299))
        #expect(Store.usage(world)?.note.missingHistory == MissingHistory(reason: .notRead, shown: since))
        await store.release()
    }

    // MARK: - A late answer

    /// The read returns after its deadline: its history is drawn and the words go, and the store is asked again at the
    /// next minute as ever.
    @Test func `a late answer is drawn, and the store asked again a minute later`() async {
        let (world, store) = await Self.overdue()
        await world.wakeup(at: 1)
        await world.published { await store.release() }
        #expect(Store.usage(world)?.note == ChartNote.none)
        #expect(Store.usage(world)?.history.points.first?.reading == .known(0.4))
        #expect(world.feed.storeReads == 1)
        await world.wakeup(at: 60)
        #expect(world.feed.storeReads == 2)
        #expect(Store.usage(world)?.note == ChartNote.none)
    }

    /// The read returns half an hour after it was asked: what the store recorded since is not in it, and would be drawn
    /// as a time when nothing was read. Discard it and ask again on the next wakeup.
    @Test func `an answer half an hour late is not drawn, and the store is asked again`() async throws {
        let (world, store) = await Self.overdue()
        await world.record(from: 1, through: 1799)
        await world.wakeup(at: 1800)
        #expect(Store.usage(world)?.note.missingHistory == Self.notRead)
        let held = try #require(world.feed.charts.reader.tasks.first)
        await store.release()
        await held.value
        await world.feed.settle()
        #expect(Store.usage(world)?.note.missingHistory == Self.notRead)
        #expect(world.feed.storeReads == 1)
        await world.wakeup(at: 1801)
        #expect(world.feed.storeReads == 2)
        #expect(Store.usage(world)?.note.missingHistory == nil)
        #expect(Store.usage(world)?.history.points.first?.reading == .known(0.4))
    }

    // MARK: - Another range or page

    @Test func `a covered hour hides a failed read without clearing it`() async {
        let (world, store) = await Self.overdue(.cpu)
        world.feed.setRange(.hour)
        await world.feed.settle()
        #expect(Store.usage(world)?.note.missingHistory == nil)
        world.feed.setRange(.week)
        await world.wakeup(at: 1, awaitingHistory: false)
        #expect(Self.saysNotRead(world))
        await store.release()
        await world.feed.settle()
        #expect(Store.usage(world)?.note.missingHistory == nil)
        #expect(Store.usage(world)?.history.points.first?.reading == .known(0.4))
    }

    @Test func `a discarded answer cannot ask for another read on its own`() async throws {
        let (world, store) = await Self.overdue(.cpu)
        let held = try #require(world.feed.charts.reader.tasks.first)
        world.clock.set(World.start.addingTimeInterval(1801))
        await store.release()
        await held.value
        await world.feed.settle()
        #expect(world.feed.storeReads == 1)
        await world.wakeup(at: 1802)
        #expect(world.feed.storeReads == 2)
        #expect(Store.usage(world)?.history.points.first?.reading == .known(0.4))
    }

    /// A new range keeps the words of a failed read until the store answers. A new page starts afresh.
    /// Each has a deadline of its own, and the stuck read's answer is never drawn for it.
    @Test(arguments: [false, true]) func `another range or page has a deadline of its own`(isPage: Bool) async {
        let (world, store) = await Self.overdue()
        if isPage {
            world.feed.setPage(.cpu)
        } else {
            world.feed.setRange(.week)
        }
        await store.waitUntilHeld(2)
        await world.wakeup(at: 1, awaitingHistory: false)
        #expect(world.feed.isReadingStore)
        if isPage {
            #expect(!Self.lines(world).isEmpty && Self.lines(world).allSatisfy { $0.note == ChartNote.none })
        } else {
            #expect(Self.saysNotRead(world))
        }
        await world.deadline.pass(ofRead: 2)
        await world.feed.settle()
        #expect(Self.saysNotRead(world))
        await world.published { await store.release() }
        #expect(Self.lines(world).allSatisfy { $0.history.points.first?.reading == .known(0.4) })
        #expect(Self.lines(world).allSatisfy { $0.note.missingHistory == nil })
        #expect(world.feed.storeReads == 2)
    }

    // MARK: - Closing

    /// Holds a feed only while something else does.
    final class Held {
        weak var feed: SystemFeed?

        init(_ feed: SystemFeed) {
            self.feed = feed
        }
    }

    /// The window closed with the read under way, or overdue: the feed goes though the read has not returned.
    @Test(arguments: [SystemRoute.overview, .cpu], [false, true])
    func `closing the window lets the feed go while the read is still held`(
        page: SystemRoute,
        isOverdue: Bool
    ) async {
        let store: FixtureHistory
        let feed: Held
        do {
            let world: World
            if isOverdue {
                (world, store) = await Self.overdue(page)
            } else {
                (world, store) = await Store.world(range: .day)
                await store.hold()
                await world.show(page, awaitingHistory: false)
                await store.waitUntilHeld()
            }
            feed = Held(world.feed)
            world.feed.close()
        }
        while feed.feed != nil, !Task.isCancelled {
            await Task.yield()
        }
        #expect(feed.feed == nil)
        #expect(await store.reads.isEmpty, "the read has not returned")
        await store.release()
    }
}
