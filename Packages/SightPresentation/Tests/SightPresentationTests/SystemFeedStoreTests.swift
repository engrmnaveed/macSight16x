// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// System's feed while the store reads (docs/engineering/views.md §11.4): nothing it publishes waits for an answer,
/// what the charts draw and say until it comes, and which answer is drawn. The store fixture holds a read until the
/// test releases it, so no test depends on how long a read takes.
@Suite(.hangCeiling)
@MainActor
struct SystemFeedStoreTests {
    typealias World = SystemWorld
    static let base = History.base

    /// Values whose usage is a different one at every second after the start, for five hundred seconds, then the same
    /// again: always a share that can be right.
    static func moving() -> SystemValues {
        var values = SystemValues()
        values.usage = { time in
            let second = max(0, time.timeIntervalSince(History.base))
            return 0.23 + second.truncatingRemainder(dividingBy: 500) / 1000
        }
        return values
    }

    /// A world over a store at 0.4 through the start, the sampler's hour recorded, no page shown yet.
    static func world(range: SystemRange, from: TimeInterval = -3599) async -> (world: World, store: FixtureHistory) {
        let store = FixtureHistory.known(0.4, through: base)
        let world = await World.make(history: .open(store), values: moving(), range: range)
        await world.record(from: from)
        return (world, store)
    }

    static func usage(_ world: World) -> SystemMetricLine? {
        world.overview?.cpu?.usage ?? world.detail?.usage
    }

    static func built(_ world: World) -> Int {
        world.feed.overviewsBuilt + world.feed.detailsBuilt
    }

    /// The headline CPU figure the shown page has now.
    static func headline(_ world: World) -> VitalReadingState? {
        guard let now = world.overview?.now ?? world.detail?.now else { return nil }
        return usage(world)?.now.state(at: now)
    }

    // MARK: - The figures never wait

    /// A full hour on the CPU detail needs no store. Dropping the day's late answer alone would leave both
    /// its read and its deadline running.
    @Test func `returning to a full hour cancels the day read and its deadline`() async {
        let (world, store) = await Self.world(range: .day)
        await store.hold()
        await world.show(.cpu, awaitingHistory: false)
        await store.waitUntilHeld()
        let tasks = world.feed.charts.reader.tasks
        world.feed.setRange(.hour)
        await world.feed.settle(awaitingHistory: false)
        #expect(tasks.count == 2)
        #expect(tasks.allSatisfy { $0.isCancelled })
        #expect(world.detail?.range == .lastHour)
        await store.release()
        await world.deadline.pass()
        for task in tasks {
            await task.value
        }
        await world.feed.settle()
        #expect(world.feed.detailsBuilt == 1)
    }

    /// The first pass needs a model now, even in the same turn as the view's request for fresh charts.
    @Test func `a first pass publishes while the same round asks the store`() async {
        let (world, store) = await Self.world(range: .day, from: -60)
        await world.show()
        await store.hold()
        world.feed.refresh()
        world.feed.take(SystemFeedMergeTests.pass(at: 0, cores: 3))
        await world.feed.settle(awaitingHistory: false)
        await store.waitUntilHeld()
        #expect(world.feed.isReadingStore)
        #expect(world.feed.storeReads == 2)
        #expect(SystemFeedMergeTests.coresShown(world) == 3)
        await store.release()
        await world.feed.settle()
    }

    /// The ticket's check: the page shown with a store read that does not answer. Each wakeup publishes its own
    /// figures, from the first on; the chart draws the sampler's hour and says nothing of what lies before it, which
    /// nobody knows yet, and the page does not say it is collecting. Then the store answers, and one model has it all.
    @Test(arguments: [SystemRoute.overview, .cpu], [SystemRange.day, .month])
    func `with a store read held, the headline figures change at each wakeup`(
        page: SystemRoute,
        range: SystemRange
    ) async throws {
        let (world, store) = await Self.world(range: range)
        await store.hold()
        await world.show(page, awaitingHistory: false)
        await store.waitUntilHeld()
        #expect(Self.built(world) == 0, "nothing but the charts asked for a model")
        for second in 1 ... 5 {
            await world.wakeup(at: TimeInterval(second), awaitingHistory: false)
            #expect(Self.headline(world) == .value(0.23 + Double(second) / 1000), "\(second) s")
            #expect(Self.built(world) == second)
        }
        let waiting = try #require(Self.usage(world))
        #expect(waiting.note == ChartNote.none)
        let hour = Self.base.addingTimeInterval(-3600)
        #expect(waiting.history.points.allSatisfy { $0.time >= hour } && !waiting.history.points.isEmpty)
        #expect(world.overview?.isCollecting ?? world.detail?.isCollecting == false)
        await store.release()
        await world.feed.settle()
        #expect(Self.built(world) == 6)
        let whole = try #require(Self.usage(world))
        #expect(whole.note == ChartNote.none)
        let first = try #require(whole.history.points.first)
        #expect(first.reading == .known(0.4))
        #expect(first.time < Self.base.addingTimeInterval(-ChartRange(range).duration + 3600))
        #expect(world.feed.storeReads == 1)
    }

    /// The once-a-minute read held: the wakeup that asks for it publishes its figures, its chart worked out from the
    /// store's last answer, so the range stays whole and nothing is said to be missing; so do the wakeups after it.
    @Test func `a held read once a minute leaves the chart whole and the figures moving`() async throws {
        let (world, store) = await Self.world(range: .day)
        await world.show()
        await store.hold()
        for second in 58 ... 62 {
            await world.wakeup(at: TimeInterval(second), awaitingHistory: false)
            #expect(Self.headline(world) == .value(0.23 + Double(second) / 1000), "\(second) s")
            let usage = try #require(Self.usage(world))
            #expect(usage.note == ChartNote.none)
            #expect(usage.history.points.first?.reading == .known(0.4))
        }
        #expect(world.feed.storeReads == 2)
        await store.release()
        await world.feed.settle()
        #expect(await store.reads.count == 2)
    }

    /// The first hour after a launch, whose early minutes the store has: until it answers the hour draws what was read
    /// since and does not say the record begins there.
    @Test func `the hour after a launch does not say when its record begins before the store answers`() async throws {
        let (world, store) = await Self.world(range: .hour, from: -299)
        await store.hold()
        await world.show(awaitingHistory: false)
        await world.wakeup(at: 1, awaitingHistory: false)
        let waiting = try #require(world.overview)
        #expect(waiting.cpu?.usage.note == ChartNote.none)
        #expect(waiting.cpu?.usage.history.points.first?.time == Self.base.addingTimeInterval(-299))
        #expect(!waiting.isCollecting)
        await store.release()
        await world.feed.settle()
        #expect(world.overview?.cpu?.usage.history.points.first?.reading == .known(0.4))
    }

    /// A ten-minute rollback moves expired reads back inside the hour. Until the first store answer
    /// the record has no known start. Afterwards the unverified join still breaks the line.
    @Test func `when the hour first needs the store, nothing says where its record begins before it answers`() async {
        let store = FixtureHistory.known(0.4, through: Self.base)
        let world = await World.make(history: .open(store), keepsTimeOrder: true)
        await world.record(from: -3899)
        await world.show()
        #expect(await store.reads.isEmpty)
        await store.hold()
        for second in -600 ... -595 {
            await world.wakeup(at: TimeInterval(second), awaitingHistory: false)
            #expect(Self.usage(world)?.note.recordedSince == nil, "\(second) s")
        }
        #expect(world.feed.storeReads == 1)
        await store.release()
        await world.feed.settle()
        #expect(Self.usage(world)?.history.points.first?.reading == .known(0.4))
        #expect(Self.usage(world)?.note.breaks.count == 1)
    }

    /// A store still opening has not answered either: a chart says nothing of where its record begins until it opens.
    @Test func `while the store opens no chart says when its record begins`() async throws {
        let world = await SystemFeedTests.shown(history: .opening, range: .day, from: -299)
        let overview = try #require(world.overview)
        #expect(overview.cpu?.usage.note == ChartNote.none)
        #expect(!overview.isCollecting)
        world.history.open(FixtureHistory(recordedThrough: nil))
        await world.wakeup(at: 1)
        #expect(world.overview?.cpu?.usage.note.recordedSince == Self.base.addingTimeInterval(-299))
        #expect(world.overview?.isCollecting == true)
    }

    // MARK: - One model for one change

    /// With a store that answers, showing the page, changing the range and the view's refresh give one model each, as
    /// when the round waited for the store: none with half a chart is published on the way.
    @Test func `showing the page, a new range and a refresh publish one model each`() async throws {
        let (world, _) = await Self.world(range: .day)
        await world.show()
        #expect(world.feed.overviewsBuilt == 1)
        for (index, range) in [SystemRange.week, .month, .day].enumerated() {
            world.feed.setRange(range)
            await world.feed.settle()
            #expect(world.feed.overviewsBuilt == 2 + index)
            #expect(world.overview?.range == ChartRange(range))
            let first = try #require(world.overview?.cpu?.usage.history.points.first)
            #expect(first.time < Self.base.addingTimeInterval(-ChartRange(range).duration + 3600))
        }
        world.clock.set(World.start.addingTimeInterval(30))
        world.feed.refresh()
        await world.feed.settle()
        #expect(world.feed.overviewsBuilt == 5)
        #expect(world.overview?.now == World.start.addingTimeInterval(30))
    }

    /// A minute at 24 h with a store that answers and passes every two seconds: a model for each wakeup, one for the
    /// view's refresh and one for the answer to the read the 59th second asks for. The passes and the store used to
    /// make it about 91.
    @Test func `a minute of the longer range builds sixty-two models`() async {
        let (world, _) = await Self.world(range: .day)
        await world.show()
        world.feed.take(SystemFeedMergeTests.pass(at: 0, cores: 1))
        await world.feed.settle()
        let built = world.feed.overviewsBuilt
        for second in 1 ... 60 {
            await world.wakeup(at: TimeInterval(second))
            if second.isMultiple(of: 2) {
                world.feed.take(SystemFeedMergeTests.pass(at: TimeInterval(second) + 0.2, cores: Double(second)))
                await world.feed.settle()
            }
        }
        world.feed.refresh()
        await world.feed.settle()
        #expect(world.feed.overviewsBuilt == built + 62)
    }

    /// The store answers while a wakeup's round reads the sampler: that round draws the answer, and the answer builds
    /// no model of its own after it.
    @Test func `an answer that comes during a round is drawn by it, once`() async {
        let (world, store) = await Self.world(range: .day)
        await Self.showAnswered(world, by: store, duringWakeupAt: 1)
        #expect(world.feed.overviewsBuilt == 1)
        #expect(Self.usage(world)?.history.points.first?.reading == .known(0.4))
    }

    /// Shows the overview with the store held, and lets the store answer while the round of a wakeup so many seconds
    /// after the start reads the sampler.
    static func showAnswered(_ world: World, by store: FixtureHistory, duringWakeupAt second: TimeInterval) async {
        await store.hold()
        await world.show(awaitingHistory: false)
        await store.waitUntilHeld()
        await world.provider.hold()
        let updates = await world.provider.record(world.samples(at: second))
        world.clock.set(World.start.addingTimeInterval(second))
        for update in updates {
            world.feed.take(update)
        }
        await world.provider.waitUntilHeld()
        await store.release()
        while world.feed.isReadingStore, !Task.isCancelled {
            await Task.yield()
        }
        await world.provider.release()
        await world.feed.settle()
    }
}

// MARK: - Which answer is drawn

extension SystemFeedStoreTests {
    /// The range changed while its first read is held: the new range is read at once, not after the old one, and the
    /// old one's answer is never drawn.
    @Test func `an answer for a range left is dropped`() async throws {
        let (world, store) = await Self.world(range: .day)
        await store.hold()
        await world.show(awaitingHistory: false)
        await store.waitUntilHeld()
        world.feed.setRange(.week)
        await store.waitUntilHeld(2)
        await store.release()
        await world.feed.settle()
        #expect(await store.reads.sorted { $0.interval < $1.interval } == [.minute, .quarterHour])
        #expect(world.feed.overviewsBuilt == 1)
        #expect(world.feed.chartsWorkedOut == 1)
        let overview = try #require(world.overview)
        #expect(overview.range == .last7Days)
        let first = try #require(overview.cpu?.usage.history.points.first)
        #expect(first.time < Self.base.addingTimeInterval(-ChartRange.last7Days.duration + 3600))
    }

    /// A week chosen after a day was drawn, the week's read held: the week does not take the day's answer meanwhile.
    @Test func `a new range does not draw the last range's answer while it waits`() async throws {
        let (world, store) = await Self.world(range: .day)
        await world.show()
        #expect(Self.usage(world)?.history.points.first?.reading == .known(0.4))
        await store.hold()
        world.feed.setRange(.week)
        await world.wakeup(at: 1, awaitingHistory: false)
        let overview = try #require(world.overview)
        #expect(overview.range == .last7Days)
        let points = try #require(overview.cpu?.usage.history.points)
        #expect(!points.isEmpty && points.allSatisfy { $0.reading != .known(0.4) })
        await store.release()
        await world.feed.settle()
        #expect(Self.usage(world)?.history.points.first?.reading == .known(0.4))
    }

    /// Asked again while its read is under way, by the view's refresh or a minute later, the store is not asked twice.
    @Test func `the store is not asked again while it reads for the same charts`() async {
        let (world, store) = await Self.world(range: .day)
        await store.hold()
        await world.show(awaitingHistory: false)
        world.feed.refresh()
        await world.feed.settle(awaitingHistory: false)
        for second in [1.0, 60, 61, 120] {
            await world.wakeup(at: second, awaitingHistory: false)
        }
        #expect(world.feed.storeReads == 1)
        await store.release()
        await world.feed.settle()
        #expect(await store.reads.count == 1)
    }

    /// The store closed while it reads: the next wakeup says history is not open, and the late answer changes nothing.
    @Test func `an answer from a store since closed is dropped`() async {
        let (world, store) = await Self.world(range: .day)
        await store.hold()
        await world.show(awaitingHistory: false)
        await store.waitUntilHeld()
        world.history.close()
        await world.wakeup(at: 1)
        let notOpen = MissingHistory(reason: .notOpen, shown: .lastHour)
        #expect(world.overview?.cpu?.usage.note.missingHistory == notOpen)
        await store.release()
        await store.waitForReads(1)
        await world.wakeup(at: 2)
        #expect(world.overview?.cpu?.usage.note.missingHistory == notOpen)
        #expect(world.feed.overviewsBuilt == 2)
    }

    /// The page hidden, and the other page opened, while the store reads: the answer builds nothing for the page left,
    /// and the page come to draws its own lines from a read of its own.
    @Test func `an answer for a page left is dropped`() async throws {
        let (world, store) = await Self.world(range: .day)
        await store.hold()
        await world.show(awaitingHistory: false)
        await store.waitUntilHeld()
        world.feed.setPage(nil)
        await world.show(.cpu, awaitingHistory: false)
        await store.waitUntilHeld(2)
        await store.release()
        await world.feed.settle()
        #expect(world.feed.overviewsBuilt == 0)
        #expect(world.feed.detailsBuilt == 1)
        let detail = try #require(world.detail)
        #expect(CPUDetailFeedTests.lines(of: detail).allSatisfy { $0.history.points.first?.reading == .known(0.4) })
        #expect(await Set(store.metricsRead.map(\.count)) == [SystemRoute.overview.lines.count, 3])
    }

    /// Hidden and shown again an hour later with the store held: the charts from before are gone, so no stretch the
    /// store may have recorded meanwhile is drawn as a break.
    @Test func `shown again, the charts from before are not drawn`() async throws {
        let (world, store) = await Self.world(range: .day)
        await world.show()
        world.feed.setPage(nil)
        await store.hold()
        await world.record(from: 7200 - 599, through: 7200)
        world.clock.set(World.start.addingTimeInterval(7200))
        await world.show(awaitingHistory: false)
        await world.wakeup(at: 7201, awaitingHistory: false)
        let overview = try #require(world.overview)
        #expect(overview.now == World.start.addingTimeInterval(7201))
        let usage = try #require(overview.cpu?.usage)
        #expect(usage.note == ChartNote.none)
        let first = try #require(usage.history.points.first)
        #expect(first.time >= Self.base.addingTimeInterval(7200 - 660))
        await store.release()
        await world.feed.settle()
    }

    // MARK: - The clock

    /// The clock set back while a read is held: the later window cannot tell where the record begins.
    /// The provider goes on holding what is after it. So the second is one that every source was read in: the newest
    /// point of a line is then one it gives first, as the sampler's ring does, and the feed goes on from it.
    @Test func `with the clock set back and the store held, nothing is dated after now`() async throws {
        let (world, store) = await Self.world(range: .day)
        await world.show()
        await store.hold()
        await world.wakeup(at: -1800, awaitingHistory: false)
        let overview = try #require(world.overview)
        #expect(overview.now == World.start.addingTimeInterval(-1800))
        #expect(overview.cpu?.usage.note.recordedSince == nil)
        #expect(SystemFeedClockTests.series(of: overview).allSatisfy { series in
            series.points.allSatisfy { $0.time <= overview.now }
        })
        await store.release()
        await world.feed.settle()
    }
}
