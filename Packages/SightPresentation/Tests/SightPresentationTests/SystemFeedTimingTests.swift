// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// When System's feed reads what (docs/engineering/views.md §11): one overview per wakeup, the hour's line at every
/// wakeup without working the chart out again, the store when shown, when the range changes and once a minute, a
/// newer "now" when the view asks; and what it says once at the top and in the battery's second line.
@Suite(.hangCeiling)
@MainActor
struct SystemFeedTimingTests {
    typealias World = SystemWorld
    static let base = History.base

    static func shown(
        history: VitalsHistoryHandle.State = .closed,
        range: SystemRange = .hour,
        values: SystemValues? = nil
    ) async -> World {
        await SystemFeedTests.shown(history: history, range: range, values: values)
    }

    // MARK: - When it reads what

    /// A wakeup is built once all four sources read every second are in, so the disk's rates are the wakeup's own
    /// even when its read comes last.
    @Test func `a wakeup is built once the disk's read is in too`() async throws {
        var values = SystemValues()
        values.read = { time in time > History.base ? 9_000_000 : 18_000_000 }
        let world = await Self.shown(values: values)
        let built = world.feed.overviewsBuilt
        let samples = world.samples(at: 1)
        for sample in samples where sample.source != DiskIOMetrics.source {
            await world.feed.take(world.provider.record(sample))
        }
        await world.feed.settle()
        #expect(world.feed.overviewsBuilt == built)
        let disk = try #require(samples.first { $0.source == DiskIOMetrics.source })
        world.clock.set(World.start.addingTimeInterval(1))
        await world.feed.take(world.provider.record(disk))
        await world.feed.settle()
        #expect(world.feed.overviewsBuilt == built + 1)
        #expect(world.overview?.disk?.read.now.state(at: World.start.addingTimeInterval(1)) == .value(9_000_000))
    }

    /// The picture is rebuilt once per sampler wakeup, not once per source, and a read of a source on its own rule
    /// between wakeups builds nothing.
    @Test func `one overview is built per wakeup`() async {
        let world = await Self.shown()
        let built = world.feed.overviewsBuilt
        for second in 1 ... 5 {
            await world.wakeup(at: TimeInterval(second))
        }
        #expect(world.feed.overviewsBuilt == built + 5)
        let alone = await world.provider.record(SystemSample.battery(
            at: Self.base.addingTimeInterval(5.5),
            SystemValues()
        ))
        world.feed.take(alone)
        world.feed.take(.sampled(MetricSample(source: PowerMetric.source, time: Self.base, readings: [:])))
        await world.feed.settle()
        #expect(world.feed.overviewsBuilt == built + 5)
    }

    /// At 1 h the line takes each new reading at its wakeup without the chart being worked out again, and the
    /// value held to now is the newest reading's.
    @Test func `the hour's line reaches each new reading without working the chart out again`() async throws {
        var values = SystemValues()
        values.usage = { time in time > History.base ? 0.5 : 0.23 }
        let world = await Self.shown(values: values)
        let worked = world.feed.chartsWorkedOut
        for second in 1 ... 10 {
            await world.wakeup(at: TimeInterval(second))
        }
        #expect(world.feed.chartsWorkedOut == worked)
        let history = try #require(world.overview?.cpu?.usage.history)
        #expect(history.points.last == VitalPoint(time: Self.base.addingTimeInterval(10), reading: .known(0.5)))
        #expect(history.readInterval == 1)
        #expect(world.overview?.cpu?.usage.now.state(at: World.start.addingTimeInterval(10)) == .value(0.5))
        // Each reading once: what is read since the newest kept point does not repeat it. And only the hour's, as a
        // working-out now would draw: the ten readings that have left the hour since the last are let go.
        #expect(Set(history.points.map(\.time)).count == history.points.count)
        #expect(history.points.count == 3600)
        #expect(history.points.first?.time == Self.base.addingTimeInterval(-3589))
    }

    /// A chart worked out before its source had read anything draws the first reading at the next wakeup, not a
    /// minute later.
    @Test func `a chart worked out before any reading draws the first at the next wakeup`() async throws {
        let world = await World.make()
        await world.show()
        #expect(world.overview?.cpu?.usage.history.points.isEmpty == true)
        await world.wakeup(at: 1)
        let history = try #require(world.overview?.cpu?.usage.history)
        #expect(history.points.map(\.time) == [Self.base.addingTimeInterval(1)])
        #expect(world.overview?.cpu?.usage.note.recordedSince == Self.base.addingTimeInterval(1))
    }

    /// The store is read when System is shown, when the range changes and once a minute, never at a wakeup in
    /// between; and the charts are worked out again with it: at the wakeup that asks, from the store's last answer, and
    /// once more from the new one.
    @Test func `the store is read when shown, when the range changes and once a minute`() async {
        let store = FixtureHistory.known(0.4, through: Self.base.addingTimeInterval(-60))
        let world = await Self.shown(history: .open(store), range: .day)
        #expect(await store.reads == [.minute])
        #expect(world.feed.chartsWorkedOut == 1)
        for second in 1 ... 58 {
            await world.wakeup(at: TimeInterval(second))
        }
        #expect(await store.reads.count == 1)
        await world.wakeup(at: 59)
        #expect(await store.reads.count == 2)
        #expect(world.feed.chartsWorkedOut == 3)
        world.feed.setRange(.week)
        await world.feed.settle()
        #expect(await store.reads == [.minute, .minute, .quarterHour])
        #expect(world.overview?.range == .last7Days)
    }

    /// While the sampler holds the whole hour, the hour's charts need no store.
    @Test func `the hour reads no store while the sampler holds it`() async {
        let store = FixtureHistory.known(0.4, through: Self.base)
        let world = await Self.shown(history: .open(store))
        for second in [1.0, 59, 60] {
            await world.wakeup(at: second)
        }
        #expect(await store.reads.isEmpty)
        #expect(world.feed.chartsWorkedOut == 2)
    }

    /// A source that cannot read, such as a desktop's battery, has no tail; it does not send the hour to the store.
    @Test func `a source that cannot read does not send the hour to the store`() async {
        var table = SystemTable.laptop
        table[BatteryMetric.source] = .unavailable(.hardwareAbsent)
        let store = FixtureHistory.known(0.4, through: Self.base)
        var world = await World.make(table: table, history: .open(store))
        world.stopped = [BatteryMetric.source: -3600]
        await world.record(from: -3599)
        await world.show()
        await world.wakeup(at: 59)
        #expect(await store.reads.isEmpty)
    }

    /// The hour's tail stops reaching the window's start between two workings-out (nothing was read for a while an
    /// hour ago, and no gap says so): a working-out now takes the store's minutes for that stretch, so the charts are
    /// worked out again at that wakeup rather than drawn on from the last time, which took none, and once more when the
    /// store has given them. Without the temperatures, which are read at other seconds: their tail stops a second
    /// before the others', and the charts would be worked out for each.
    @Test func `when the hour's tail stops reaching the window's start, the charts are worked out again`() async {
        let store = FixtureHistory.known(0.4, through: Self.base)
        let table = SystemTable.laptop.filter { $0.key != TemperatureMetric.source }
        let world = await World.make(table: table, history: .open(store))
        await world.record(from: -3599, through: -3595)
        await world.record(from: -3400)
        await world.show()
        #expect(await store.reads.isEmpty)
        for second in 1 ... 6 {
            await world.wakeup(at: TimeInterval(second))
        }
        #expect(world.feed.chartsWorkedOut == 3)
        #expect(await store.reads == [.minute])
        #expect(world.overview?.cpu?.usage.history.points.first?.reading == .known(0.4))
    }

    /// While the store is still opening nothing is said to be missing; once it opens, the next wakeup reads it.
    @Test func `a store that opens after System is shown is read at the next wakeup`() async {
        let world = await Self.shown(history: .opening, range: .day)
        #expect(world.overview?.cpu?.usage.note.missingHistory == nil)
        let store = FixtureHistory.known(0.4, through: Self.base)
        world.history.open(store)
        await world.wakeup(at: 1)
        #expect(await store.reads.count == 1)
        #expect(world.feed.chartsWorkedOut == 3)
        #expect(world.overview?.cpu?.usage.history.points.first?.reading == .known(0.4))
        world.history.close()
        await world.wakeup(at: 2)
        #expect(world.overview?.cpu?.usage.note.missingHistory == MissingHistory(reason: .notOpen, shown: .lastHour))
    }

    /// The view asks once a minute: the overview moves to the newer "now" though nothing was read.
    @Test func `a refresh publishes a newer now with nothing new read`() async {
        let world = await Self.shown()
        world.clock.set(World.start.addingTimeInterval(30))
        world.feed.refresh()
        await world.feed.settle()
        #expect(world.overview?.now == World.start.addingTimeInterval(30))
    }

    @Test func `after it closes nothing is published`() async {
        let world = await Self.shown()
        world.feed.close()
        await world.wakeup(at: 1)
        world.feed.refresh()
        await world.feed.settle()
        #expect(world.overview == nil)
    }

    // MARK: - Notices

    @Test func `while the Mac is offline System says so once, since it lost its connection`() async {
        var values = SystemValues()
        values.connectivity = { time in
            Double((time > History.base.addingTimeInterval(-120) ? NetworkConnectivity.notConnected : .connected)
                .rawValue)
        }
        let world = await Self.shown(values: values)
        // The network is read 40 µs into each wakeup (`SystemSample.wakeup`).
        #expect(world.overview?.notices == [.offline(since: Self.base.addingTimeInterval(-119 + 0.000_04))])

        var never = SystemValues()
        never.connectivity = { _ in Double(NetworkConnectivity.notConnected.rawValue) }
        let offline = await Self.shown(values: never)
        #expect(offline.overview?.notices == [.offline(since: nil)])

        var vpn = SystemValues()
        vpn.connectivity = { _ in Double(NetworkConnectivity.needsConnection.rawValue) }
        let onDemand = await Self.shown(values: vpn)
        #expect(onDemand.overview?.notices.isEmpty == true)
    }

    @Test func `the battery's second line follows what it is doing`() async {
        var charging = SystemValues()
        charging.batteryState = { _ in Double(BatteryState.charging.rawValue) }
        let world = await Self.shown(values: charging)
        #expect(world.overview?.battery?.timeLine == .untilFull(.unknown(.notReported)))
        var full = SystemValues()
        full.batteryState = { _ in Double(BatteryState.full.rawValue) }
        #expect(await Self.shown(values: full).overview?.battery?.timeLine == SystemBatteryLine.none)
    }
}
