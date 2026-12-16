// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The CPU and memory dropdowns in Glance (docs/engineering/views.md §6.7): each route builds its first model before
/// the swap, a route that was left publishes nothing, only the route shown is built, the chart's lines read the hour
/// once and then only what is new, readings are judged by the board's times, nothing is dated after "now", and the
/// top users come from the latest pass under the lists' age rule.
@MainActor
struct DropdownFeedTests {
    /// "Now" when the world is made: the history tests' day at 10:00.
    static let now = History.base
    static let gibibyte = 1_073_741_824.0

    /// The CPU and the memory covering what their dropdowns read, the network, a battery and disk space, on the live
    /// rules: one second while watched, five otherwise.
    static let table: [MetricSourceID: SourceCapabilities] = {
        var table = GlanceTable.laptop
        table[CPUFacts.source] = SystemTable.cpu
        table[MemoryFacts.source] = SourceCapabilities(
            coverage: Dictionary(uniqueKeysWithValues: MemoryMetric.all.map { ($0, .exact) })
        )
        return table
    }()

    /// What the CPU's dropdown reads, and nothing else.
    static let cpuMetrics: Set<MetricName> = [
        CPUMetric.usage, CPUMetric.user, CPUMetric.system, CPUMetric.coreUsage,
        CPUMetric.loadOneMinute, CPUMetric.loadFiveMinutes, CPUMetric.loadFifteenMinutes,
    ]

    /// Every answer to "keep the per-process sampler running", in order.
    @MainActor
    final class Holds {
        private(set) var asked: [Bool] = []

        func add(_ hold: Bool) {
            asked.append(hold)
        }
    }

    struct World {
        let feed: GlanceFeed
        let provider: ScriptedProvider
        let processes: ScriptedProcesses
        let board: AttentionBoard
        let clock: TestNow
        let holds: Holds
    }

    /// A Glance feed as the app makes it, over a scripted provider, a scripted per-process provider and one attention
    /// board, on a clock the test moves; every second from `first` seconds before now recorded, unless told otherwise.
    static func world(
        minute: Bool = true,
        first: Int = -60,
        processes: Bool = true,
        keepsTimeOrder: Bool = false
    ) async -> World {
        let provider = ScriptedProvider(table: table, keepsTimeOrder: keepsTimeOrder)
        await provider.set(facts: SystemTable.cores)
        await provider.set(facts: MemoryFacts(physicalMemory: SystemTable.installed))
        if minute {
            await provider.record(samples(from: first, to: 0))
        }
        let clock = TestNow(now)
        let scripted = ScriptedProcesses()
        let board = AttentionBoard(provider: provider, processes: processes ? scripted : nil, now: clock.closure)
        let holds = Holds()
        let feed = GlanceFeed(
            provider: provider,
            now: clock.closure,
            meter: { nil },
            board: board,
            processes: processes ? scripted : nil,
            holdProcesses: { holds.add($0) },
            refreshInterval: .seconds(3600)
        )
        return World(feed: feed, provider: provider, processes: scripted, board: board, clock: clock, holds: holds)
    }

    /// The CPU's and the memory's readings at each second from `first` to `last` seconds after now, at the copy
    /// guide's values (A7a, A7b).
    static func samples(from first: Int, to last: Int, used: Double = 0.61 * 24) -> [MetricSample] {
        (first ... last).flatMap { second in
            let time = now.addingTimeInterval(Double(second))
            return [SystemSample.cpu(at: time, SystemValues()), memory(at: time.addingTimeInterval(0.000_02), used)]
        }
    }

    /// The memory's readings at a time: in use, its share, app, wired and compressed memory, no swap, pressure normal.
    static func memory(at time: Date, _ used: Double = 0.61 * 24) -> MetricSample {
        MetricSample(source: MemoryFacts.source, time: time, readings: [
            MetricID(MemoryMetric.usedShare): .known(used / 24),
            MetricID(MemoryMetric.used): .known(used * gibibyte),
            MetricID(MemoryMetric.app): .known(9.8 * gibibyte),
            MetricID(MemoryMetric.wired): .known(3.1 * gibibyte),
            MetricID(MemoryMetric.compressed): .known(1.7 * gibibyte),
            MetricID(MemoryMetric.swapUsed): .known(0),
            MetricID(MemoryMetric.swapTotal): .known(0),
            MetricID(MemoryMetric.pressure): .known(Double(MemoryPressure.normal.rawValue)),
        ])
    }

    static func cpu(_ feed: GlanceFeed) -> CPUDropdown? {
        guard case let .cpu(model)? = feed.dropdown else { return nil }
        return model
    }

    static func memory(_ feed: GlanceFeed) -> MemoryDropdown? {
        guard case let .memory(model)? = feed.dropdown else { return nil }
        return model
    }

    // MARK: - The swap

    @Test func `a dropdown's first model is built before the swap, and the strip shows until then`() async throws {
        let world = await Self.world()
        await world.feed.open()
        #expect(world.feed.route == .strip)
        await world.provider.hold()
        let showing = Task { await world.feed.show(.cpu) }
        await world.provider.waitUntilHeld()
        #expect(world.feed.route == .strip)
        #expect(world.feed.model != nil)
        #expect(world.feed.dropdown == nil)
        await world.provider.release()
        await showing.value
        #expect(world.feed.route == .dropdown(.cpu))
        let model = try #require(Self.cpu(world.feed))
        #expect(model.now == Self.now)
        #expect(world.feed.model == nil)
        #expect(world.feed.dropdownsPublished == 1)
    }

    @Test func `going back builds the strip's first model before the swap, and the dropdown shows until then`() async {
        let world = await Self.world()
        await world.feed.open()
        await world.feed.show(.memory)
        await world.provider.hold()
        let going = Task { await world.feed.back() }
        await world.provider.waitUntilHeld()
        #expect(world.feed.route == .dropdown(.memory))
        #expect(Self.memory(world.feed) != nil)
        #expect(world.feed.model == nil)
        await world.provider.release()
        await going.value
        #expect(world.feed.route == .strip)
        #expect(world.feed.dropdown == nil)
        #expect(world.feed.model?.tiles.map(\.kind) == [.cpu, .memory, .network, .battery])
    }

    @Test func `a dropdown left before its first model publishes nothing`() async {
        let world = await Self.world()
        await world.feed.open()
        await world.provider.hold()
        let showing = Task { await world.feed.show(.cpu) }
        await world.provider.waitUntilHeld()
        let going = Task { await world.feed.back() }
        await world.provider.release()
        await showing.value
        await going.value
        #expect(world.feed.route == .strip)
        #expect(world.feed.dropdown == nil)
        #expect(world.feed.model != nil)
        #expect(world.feed.dropdownsPublished == 0)
    }

    @Test func `a dropdown left for another publishes only the other`() async {
        let world = await Self.world()
        await world.feed.open()
        await world.provider.hold()
        let cpu = Task { await world.feed.show(.cpu) }
        await world.provider.waitUntilHeld()
        let memory = Task { await world.feed.show(.memory) }
        await world.provider.release()
        await cpu.value
        await memory.value
        #expect(world.feed.route == .dropdown(.memory))
        #expect(Self.memory(world.feed) != nil)
        #expect(world.feed.dropdownsPublished == 1)
    }

    @Test func `closing while a dropdown's first model is built publishes nothing`() async {
        let world = await Self.world()
        await world.feed.open()
        await world.provider.hold()
        let showing = Task { await world.feed.show(.cpu) }
        await world.provider.waitUntilHeld()
        world.feed.close()
        await world.provider.release()
        await showing.value
        #expect(world.feed.route == .strip)
        #expect(world.feed.dropdown == nil)
        #expect(world.feed.model == nil)
        #expect(world.feed.dropdownsPublished == 0)
    }

    /// A strip's model under way when a dropdown is asked for is for a route that was left: it is not published over
    /// the dropdown.
    @Test func `a strip's model under way when a dropdown opens is not published`() async {
        let world = await Self.world()
        await world.feed.open()
        let changes = world.feed.modelChanges
        world.clock.set(Self.now.addingTimeInterval(0.5))
        await world.provider.hold()
        let refreshing = Task { await world.feed.refresh() }
        await world.provider.waitUntilHeld()
        let showing = Task { await world.feed.show(.cpu) }
        await world.provider.release()
        await refreshing.value
        await showing.value
        #expect(world.feed.route == .dropdown(.cpu))
        #expect(world.feed.model == nil)
        #expect(world.feed.modelChanges == changes)
    }

    @Test func `the same route again does nothing, and closed nothing is shown`() async {
        let world = await Self.world()
        await world.feed.show(.cpu)
        #expect(world.feed.dropdown == nil)
        #expect(world.feed.dropdownsBuilt == 0)
        await world.feed.open()
        await world.feed.back()
        #expect(world.feed.route == .strip)
        await world.feed.show(.cpu)
        await world.feed.show(.cpu)
        #expect(world.feed.dropdownsBuilt == 1)
        world.feed.close()
        #expect(world.feed.route == .strip)
        #expect(world.feed.dropdown == nil)
        await world.feed.refresh()
        #expect(world.feed.dropdownsBuilt == 1)
        // Glance always opens on the strip.
        await world.feed.open()
        #expect(world.feed.route == .strip)
        #expect(world.feed.model != nil)
    }

    // MARK: - What is built and read

    @Test func `only the route shown is built, and only its metrics are read`() async {
        let world = await Self.world()
        await world.feed.open()
        await world.feed.show(.cpu)
        let built = world.feed.modelsBuilt
        await world.provider.forgetPointReads()
        await world.feed.refresh()
        #expect(world.feed.modelsBuilt == built)
        #expect(world.feed.dropdownsBuilt == 2)
        let reads = await world.provider.pointReads
        #expect(!reads.isEmpty)
        #expect(reads.allSatisfy { Self.cpuMetrics.contains($0.metric.name) })
        await world.feed.back()
        let dropdowns = world.feed.dropdownsBuilt
        await world.provider.forgetPointReads()
        await world.feed.refresh()
        #expect(world.feed.dropdownsBuilt == dropdowns)
        let stripReads = await world.provider.pointReads
        #expect(!stripReads.contains { [CPUMetric.user, CPUMetric.system].contains($0.metric.name) })
    }

    /// The chart's lines are read for the hour, and the minute before it, once, when the dropdown is shown, then from
    /// the newest point kept.
    @Test func `the chart's lines read the hour once, then only what is new`() async throws {
        let world = await Self.world()
        await world.feed.open()
        await world.provider.forgetPointReads()
        await world.feed.show(.cpu)
        let first = await world.provider.pointReads.filter { $0.metric == MetricID(CPUMetric.user) }
        #expect(first.map(\.since) == [Self.now.addingTimeInterval(-3660)])
        await world.provider.record(Self.samples(from: 1, to: 1))
        world.clock.set(Self.now.addingTimeInterval(1.5))
        await world.provider.forgetPointReads()
        await world.feed.refresh()
        let next = await world.provider.pointReads.filter { $0.metric == MetricID(CPUMetric.user) }
        #expect(next.map(\.since) == [Self.now])
        let model = try #require(Self.cpu(world.feed))
        #expect(model.user.series.points.first?.time == Self.now.addingTimeInterval(-60))
        #expect(model.user.series.points.last?.time == Self.now.addingTimeInterval(1))
        #expect(model.user.series.points.count == 62)
    }

    @Test func `the memory chart's three lines read the hour once, then only what is new`() async throws {
        let world = await Self.world()
        await world.feed.open()
        await world.provider.forgetPointReads()
        await world.feed.show(.memory)
        let parts = [MemoryMetric.app, MemoryMetric.wired, MemoryMetric.compressed].map { MetricID($0) }
        let first = await world.provider.pointReads.filter { parts.contains($0.metric) }
        #expect(first.map(\.since) == Array(repeating: Self.now.addingTimeInterval(-3660), count: 3))
        await world.provider.record(Self.samples(from: 1, to: 2))
        world.clock.set(Self.now.addingTimeInterval(2.5))
        await world.provider.forgetPointReads()
        await world.feed.refresh()
        let next = await world.provider.pointReads.filter { parts.contains($0.metric) }
        #expect(next.map(\.since) == Array(repeating: Self.now.addingTimeInterval(0.000_02), count: 3))
        let model = try #require(Self.memory(world.feed))
        #expect(model.app.series.points.count == 63)
    }
}
