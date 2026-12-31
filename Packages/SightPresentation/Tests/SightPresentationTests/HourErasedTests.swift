// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The sampler's hour erased while the app shows it (docs/engineering/architecture.md §6.4): the meter lets go of the
/// network row's peak, System reads the hour and works its charts out again at once, a dropdown finds at its next build
/// that what it kept is gone, and the wiring erases the live sampler's hour and nothing of demo mode's. The limit is a
/// ceiling for a test that waits for an update that never comes.
@Suite(.hangCeiling)
@MainActor
struct HourErasedTests {
    typealias Fix = Meter

    // MARK: - The meter

    /// 10 MB/s half an hour ago, and 90 KB/s now: two cells, as `MeterQuantizerTests` pins. With no hour behind it,
    /// 90 KB/s fills the row.
    @Test func `the network row's peak goes with the hour, and the picture stays until the next wakeup`() async {
        let calm = await MeterFeedTests.calmFeed()
        let provider = calm.provider
        _ = await provider.eraseHistory()
        for (seconds, rate) in [(-1800, 10_000_000.0), (0, 90000)] {
            await provider.record(MeterSample.network(received: rate, sent: 0, at: Fix.at(seconds)))
        }
        _ = await calm.feed.begin()
        #expect(calm.display.shown.last?.image.picture.rows[2] == 2)

        await calm.feed.take(provider.eraseHistory())
        #expect(calm.feed.picturesWorkedOut == 1)
        #expect(calm.display.shown.count == 1)

        calm.clock.set(Fix.at(1).addingTimeInterval(0.01))
        for sample in [
            MeterSample.cpu(0.23, at: Fix.at(1)),
            MeterSample.memory(0.61, pressure: .normal, at: Fix.at(1)),
            MeterSample.network(received: 90000, sent: 0, at: Fix.at(1)),
        ] {
            await calm.feed.take(provider.record(sample))
        }
        #expect(calm.feed.picturesWorkedOut == 2)
        #expect(calm.display.shown.last?.image.picture == MeterPicture(cpu: 1, memory: 2, network: 4, agents: 0))
    }

    /// Subscribed after the hour was read, the meter would keep the peak of an hour erased in between.
    @Test func `the meter subscribes before it reads the hour`() async {
        let calm = await MeterFeedTests.calmFeed()
        _ = await calm.feed.begin()
        #expect(await calm.provider.pointReadsBeforeUpdates == [0])
    }

    /// Two of three reads are in, then the hour is erased: the third is not worked out with two that are gone.
    @Test func `what is in of an open wakeup is erased with the hour`() {
        let updates: [VitalsUpdate] = [
            MeterWakeupsTests.sample(MeterSources.cpu, MeterWakeupsTests.at(1)),
            MeterWakeupsTests.sample(MeterSources.memory, MeterWakeupsTests.at(1)),
            .historyErased,
            MeterWakeupsTests.sample(MeterSources.network, MeterWakeupsTests.at(2)),
            MeterWakeupsTests.sample(MeterSources.cpu, MeterWakeupsTests.at(2)),
            MeterWakeupsTests.sample(MeterSources.memory, MeterWakeupsTests.at(2)),
        ]
        #expect(MeterWakeupsTests.decisions(updates) == [false, false, false, false, false, true])
    }

    // MARK: - System

    /// The erase alone or both the board's watch and the erase can lie in the future. Neither starts a
    /// second wait when the clock reaches its old date again.
    @Test(arguments: [-120.0, 10])
    func `a clock set back after an erase cannot keep a silent GPU on its way`(start: TimeInterval) async throws {
        let world = await SystemWorld.make()
        await world.show()
        world.clock.set(SystemWorld.start.addingTimeInterval(120))
        await world.feed.take(world.provider.eraseHistory())
        await world.feed.settle()
        for elapsed in [0.0, 30, 31, 60, 120, 240] {
            world.clock.set(SystemWorld.start.addingTimeInterval(start + elapsed))
            world.feed.refresh()
            await world.feed.settle()
            let overview = try #require(world.overview)
            let gpu = overview.gpu?.usage.now
            switch elapsed {
            case 0, 30: #expect(gpu?.state(at: overview.now) == .notReadYet)
            case 31: #expect(gpu?.state(at: overview.now) == .noReading(nil))
            default: #expect(gpu?.availability == .unavailable(nil))
            }
        }
    }

    /// Every reading an overview's lines hold.
    static func points(of overview: SystemOverview?) -> [VitalPoint] {
        overview.map { SystemFeedClockTests.series(of: $0).flatMap(\.points) } ?? []
    }

    @Test func `a page of System drops the hour as soon as it is told, before anything new is read`() async {
        let world = await SystemWorld.make()
        await world.record(from: -3599)
        await world.show()
        #expect(world.overview?.cpu?.usage.history.points.isEmpty == false)
        await world.feed.take(world.provider.eraseHistory())
        await world.feed.settle()
        #expect(world.overview != nil)
        #expect(Self.points(of: world.overview).isEmpty)
    }

    /// The figures macOS does not document are given up after a minute without one, and their rows and panels go. An
    /// erase leaves none, however long someone has looked: that is a look that begins, and nothing has stopped.
    @Test func `the sensors, the powers and the GPU are not read yet after an erase, and keep their places`() async {
        let world = await SystemSensorsLookTests.shown(SystemSensorsLookTests.values())
        await SystemSensorsLookTests.run(world, from: 1, through: 90)
        await world.feed.take(world.provider.eraseHistory())
        await world.feed.settle()
        for row in SystemSensorsLookTests.Row.allCases {
            let state = world.overview.flatMap { row.metric(in: $0)?.state(at: $0.now) }
            #expect(state == .notReadYet, "\(row)")
        }
        #expect(world.overview?.panels.suffix(2) == [.sensors, .gpu])
        await world.wakeup(at: 91)
        #expect(world.overview.map { SystemSensorsLookTests.Row.gpu.metric(in: $0)?.state(at: $0.now) }
            == .value(SystemSensorsLookTests.Row.gpu.value(at: 91)))
    }

    /// The update lost, as by a subscriber that fell behind: the next wakeup finds that the sampler does not hold the
    /// newest point kept, though it holds a newer one. That is so of every line of the CPU's page, which are all read
    /// each second; one with nothing newer would tell it by itself.
    @Test func `a page of System that was not told drops the hour at the next wakeup`() async throws {
        let world = await SystemWorld.make()
        await world.record(from: -3599)
        await world.show(.cpu)
        #expect(world.detail?.user.history.points.isEmpty == false)
        _ = await world.provider.eraseHistory()
        await world.wakeup(at: 1)
        let user = try #require(world.detail?.user)
        #expect(user.now.series.points.map(\.time) == [History.base.addingTimeInterval(1)])
        #expect(user.history.points.map(\.time) == [History.base.addingTimeInterval(1)])
    }

    /// The store erased and then the hour, as the app does it, with the store's next answer held: the next wakeup draws
    /// what was read since, and not what the store had answered before.
    @Test func `a page of a day draws nothing that the store answered before the erase`() async {
        let (world, store) = await SystemFeedStoreTests.world(range: .day)
        await world.show()
        #expect(SystemFeedStoreTests.usage(world)?.history.points.first?.reading == .known(0.4))
        await store.erase()
        await store.hold()
        await world.feed.take(world.provider.eraseHistory())
        await world.wakeup(at: 1, awaitingHistory: false)
        let since = [History.base.addingTimeInterval(1)]
        #expect(SystemFeedStoreTests.usage(world)?.history.points.map(\.time) == since)
        await store.release()
        await world.feed.settle()
        #expect(SystemFeedStoreTests.usage(world)?.history.points.map(\.time) == since)
    }

    /// A wakeup's round has read the lines and waits for the sampler's table when the hour is erased. It publishes
    /// nothing: the only model after the erase is the one the erase asks for.
    @Test(arguments: [SystemRoute.overview, .cpu])
    func `a round of System that had read the hour when it was erased publishes nothing`(page: SystemRoute) async {
        let world = await SystemWorld.make()
        await world.record(from: -3599)
        await world.show(page)
        let built = SystemFeedStoreTests.built(world)
        await world.provider.hold()
        for update in await world.provider.record(world.samples(at: 1)) {
            world.feed.take(update)
        }
        await world.provider.waitUntilHeld()
        await world.feed.take(world.provider.eraseHistory())
        await world.provider.release()
        await world.feed.settle()
        #expect(SystemFeedStoreTests.built(world) == built + 1)
        #expect(SystemFeedStoreTests.usage(world)?.history.points.isEmpty == true)
    }

    /// The page goes out of sight while a round reads the hour, and the hour is erased before that read answers.
    @Test func `a round of System that ends after the erase leaves nothing it read with a page out of sight`() async {
        let world = await SystemWorld.make()
        await world.record(from: -3599)
        await world.show()
        await world.provider.hold(.points)
        world.feed.refresh()
        await world.provider.waitUntilHeld()
        world.feed.setPage(nil)
        world.feed.hourErased()
        await world.provider.release()
        await world.feed.settle()
        #expect(world.feed.tails.points.isEmpty)
    }

    /// The page in sight keeps its model until the next, and goes out of sight, or gives way to the other page, before
    /// that has come.
    @Test(arguments: [SystemRoute.overview, .cpu], [SystemRange.hour, .day, .month])
    func `a page of System hidden before its next model after the erase lets go of the old one`(
        page: SystemRoute,
        range: SystemRange
    ) async {
        let (world, store) = await SystemFeedStoreTests.world(range: range)
        for next in [nil, page == .cpu ? SystemRoute.overview : .cpu] {
            await world.show(page)
            #expect(SystemFeedStoreTests.usage(world)?.history.points.isEmpty == false)
            await store.erase()
            _ = await world.provider.eraseHistory()
            world.feed.hourErased()
            #expect(SystemFeedStoreTests.usage(world)?.history.points.isEmpty == false, "it stays while it is shown")
            world.feed.setPage(next)
            #expect(world.overview == nil && world.detail == nil)
            #expect(world.feed.tails.points.isEmpty)
            await world.feed.settle()
            world.feed.setPage(nil)
            await world.record(from: -3599)
        }
    }

    /// Once the next model has come the page keeps that one, as it always does.
    @Test(arguments: [SystemRoute.overview, .cpu])
    func `a page of System hidden after its next model after the erase keeps that one`(page: SystemRoute) async {
        let world = await SystemWorld.make()
        await world.record(from: -3599)
        await world.show(page)
        await world.feed.take(world.provider.eraseHistory())
        await world.feed.settle()
        world.feed.setPage(nil)
        #expect(world.overview != nil || world.detail != nil)
        #expect(SystemFeedStoreTests.usage(world)?.history.points.isEmpty == true)
    }

    /// The page is in sight again and draws what it kept, as its first new model is still to come: the sampler's table
    /// is held, which the feed asks for before that.
    @Test func `a page of System that is coming into sight at the erase draws nothing that it kept`() async {
        let world = await SystemWorld.make()
        await world.record(from: -3599)
        await world.show()
        world.feed.setPage(nil)
        await world.provider.hold()
        world.feed.setPage(.overview)
        await world.provider.waitUntilHeld()
        #expect(!Self.points(of: world.overview).isEmpty)
        _ = await world.provider.eraseHistory()
        world.feed.hourErased()
        #expect(Self.points(of: world.overview).isEmpty)
        await world.provider.release()
        await world.feed.settle()
        #expect(world.overview != nil)
        #expect(Self.points(of: world.overview).isEmpty)
    }

    // MARK: - Glance

    /// Glance takes no updates: it reads each second. New readings are in before the next build, so a read from the
    /// newest point kept on gives something, but not that point.
    @Test func `a dropdown drops the hour at its next build, with new readings in`() async throws {
        let world = await DropdownFeedTests.world()
        await world.feed.open()
        await world.feed.show(.cpu)
        #expect(DropdownFeedTests.cpu(world.feed)?.user.series.points.count == 61)
        _ = await world.provider.eraseHistory()
        await world.provider.record(DropdownFeedTests.samples(from: 1, to: 2))
        world.clock.set(DropdownFeedTests.now.addingTimeInterval(2.5))
        await world.feed.refresh()
        let model = try #require(DropdownFeedTests.cpu(world.feed))
        #expect(model.user.series.points.map(\.time) == [1, 2].map(DropdownFeedTests.now.addingTimeInterval))
    }

    @Test func `a dropdown drops the hour at its next build, with nothing new read`() async throws {
        let world = await DropdownFeedTests.world()
        await world.feed.open()
        await world.feed.show(.cpu)
        _ = await world.provider.eraseHistory()
        await world.feed.refresh()
        let model = try #require(DropdownFeedTests.cpu(world.feed))
        #expect(model.user.series.points.isEmpty)
    }

    // MARK: - The wiring

    @Test func `live, the wiring erases its sampler's hour`() async {
        let wiring = VitalsWiringLiveTests.liveWiring(factory: CallCount(), store: CallCount())
        var updates = await wiring.provider.updates().makeAsyncIterator()
        await wiring.erase {}
        #expect(await updates.next() == .historyErased)
    }

    @Test func `in demo mode there is no sampler to erase, and the made-up hour stays`() async {
        let provider = ScriptedProvider()
        await provider.record(MeterSample.cpu(0.23, at: Fix.start))
        let demo = DemoVitalsInput(provider: provider, now: { Fix.start })
        let wiring = VitalsWiring(demo: demo, storeSession: { _, _ in })
        await wiring.erase {}
        #expect(await provider.latest(of: MetricID(CPUMetric.usage)) != nil)
    }
}
