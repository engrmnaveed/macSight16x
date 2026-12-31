// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// Glance's model from a provider (docs/engineering/views.md §6.4): each tile's value, trend and availability from
/// points and gaps, the fourth tile's choice, how long a reading stands for now after Glance opens, the status lines,
/// the header's meter, and what is watched while Glance is open.
@Suite(.hangCeiling)
@MainActor
struct GlanceFeedTests {
    typealias Fix = Meter

    /// Glance opens a minute and a few hundredths of a second after `Fix.start`, just after the read of that second.
    static let openedAt = Fix.at(60).addingTimeInterval(0.01)

    /// A feed over a provider at a clock, with the watched sources it asked for.
    struct Glance {
        let feed: GlanceFeed
        let provider: ScriptedProvider
        let clock: TestNow
        let watched: Watched
    }

    /// Every set of sources the feed asked to be watched, in order.
    @MainActor
    final class Watched {
        private(set) var asked: [Set<MetricSourceID>] = []

        func add(_ sources: Set<MetricSourceID>) {
            asked.append(sources)
        }
    }

    static func glance(
        _ provider: ScriptedProvider,
        meter: MeterPicture? = MeterPicture(cpu: 1, memory: 2, network: 2, agents: 0),
        refresh: Duration = .seconds(3600)
    ) -> Glance {
        let clock = TestNow(openedAt)
        let watched = Watched()
        let feed = GlanceFeed(
            provider: provider,
            now: clock.closure,
            meter: { meter },
            watch: { watched.add($0) },
            refreshInterval: refresh
        )
        return Glance(feed: feed, provider: provider, clock: clock, watched: watched)
    }

    /// The calm minute before `openedAt`: CPU climbing from 10% to 50%, memory at 61%, the network at the copy guide's
    /// rates, all read every second; the battery at 78% every five seconds; the network connected.
    static func calmMinute(_ provider: ScriptedProvider, battery: Bool = true) async {
        for second in 0 ... 60 {
            let time = Fix.at(second)
            await provider.record(MeterSample.cpu(0.1 + 0.4 * Double(second) / 60, at: time))
            await provider.record(MeterSample.memory(0.61, pressure: .normal, at: time))
            await provider.record(MetricSample(source: MeterSources.network, time: time, readings: [
                MetricID(NetworkMetrics.receivedRate): .known(4_200_000),
                MetricID(NetworkMetrics.sentRate): .known(310_000),
                MetricID(NetworkMetrics.connectivity): .known(Double(NetworkConnectivity.connected.rawValue)),
            ]))
            if battery, second.isMultiple(of: 5) {
                await provider.record(MetricSample(
                    source: BatteryMetric.source,
                    time: time,
                    readings: [MetricID(BatteryMetric.charge): .known(0.78)]
                ))
            }
        }
    }

    // MARK: - Tiles

    /// The watched CPU reads every second, but its slowest interval is five seconds. Nine seconds still join,
    /// ten or more do not, even though the sampler reported no gap.
    @Test func `a quiet stretch breaks the line in both the tile and the dropdown`() async throws {
        let world = await DropdownFeedTests.world(minute: false)
        let now = DropdownFeedTests.now
        await world.feed.open()
        await world.board.settle()
        for second in [-30.0, -21, -11, 0] {
            await world.provider.record(SystemSample.cpu(at: now.addingTimeInterval(second), SystemValues()))
        }
        await world.feed.refresh()
        let tile = try #require(world.feed.model?.tiles.first.map(GlanceTileText.metrics)?.first)
        await world.feed.show(.cpu)
        let dropdown = try #require(DropdownFeedTests.cpu(world.feed))
        for (metric, span) in [(tile, 60.0), (dropdown.user, 3600)] {
            let window = DateInterval(start: now.addingTimeInterval(-span), end: now)
            #expect(metric.series.readInterval == 1)
            #expect(metric.lines(in: window).map(\.count) == [2, 1, 1])
            let data = try JSONEncoder().encode(metric.series)
            let decoded = try JSONDecoder().decode(VitalSeries.self, from: data)
            #expect(decoded.runs(as: .fraction).map(\.count) == [2, 1, 1])
        }
    }

    @Test func `the tiles are CPU, memory, network and battery, each with its value and trend`() async throws {
        let provider = ScriptedProvider(table: GlanceTable.laptop)
        await Self.calmMinute(provider)
        let glance = Self.glance(provider)
        await glance.feed.open()
        let model = try #require(glance.feed.model)
        #expect(model.tiles.map(\.kind) == [.cpu, .memory, .network, .battery])
        #expect(model.now == Self.openedAt)
        let shown = GlanceTileText.shown(model)
        #expect(shown == ["50%", "61%", "4.2 MB/s", "310 KB/s", "78%"])
        let trends = GlanceTileText.trends(model)
        #expect(trends == [.rising, .steady, .steady, .steady, .steady])
        let metrics = model.tiles.flatMap(GlanceTileText.metrics)
        #expect(metrics.allSatisfy { $0.availability == .available })
    }

    @Test func `a source that has not answered reads not read yet, and one that cannot read says so`() async throws {
        var table = GlanceTable.laptop
        table[MeterSources.cpu] = nil
        table[MeterSources.memory] = .unavailable(.interfaceMissing)
        let provider = ScriptedProvider(table: table)
        await Self.calmMinute(provider)
        let glance = Self.glance(provider)
        await glance.feed.open()
        let model = try #require(glance.feed.model)
        let tiles = model.tiles.flatMap(GlanceTileText.metrics)
        #expect(tiles[0].availability == .notAnsweredYet)
        #expect(tiles[0].state(at: model.now) == .notReadYet)
        #expect(tiles[1].state(at: model.now) == .unavailable(.notSupportedBySystem))
        #expect(GlanceTileText.shown(model).prefix(2) == ["[not read yet]", "Unavailable"])
    }

    @Test func `a source that can read but has read nothing yet reads not read yet`() async throws {
        let provider = ScriptedProvider(table: GlanceTable.laptop)
        let glance = Self.glance(provider)
        await glance.feed.open()
        let model = try #require(glance.feed.model)
        #expect(GlanceTileText.shown(model) == Array(repeating: "[not read yet]", count: 5))
    }

    @Test func `inside a gap a tile has no reading, with the gap's reason`() async throws {
        let provider = ScriptedProvider(table: GlanceTable.laptop)
        await Self.calmMinute(provider)
        let gap = try #require(
            ObservationGap(from: Fix.at(60).addingTimeInterval(0.005), to: Fix.at(61), reason: .sourceFailed)
        )
        await provider.record(gap, of: MeterSources.memory)
        let glance = Self.glance(provider)
        await glance.feed.open()
        let model = try #require(glance.feed.model)
        let memory = try #require(model.tiles.first { $0.kind == .memory }.map(GlanceTileText.metrics)?.first)
        #expect(memory.state(at: model.now) == .noReading(.sourceFailed))
        #expect(memory.series.gaps == [gap])
        #expect(GlanceTileText.shown(model)[1] == "No reading")
    }

    /// The window covers the minute a sparkline draws plus the slowest interval and the slack, so a source read every
    /// minute still has a line from the left edge; nothing older is read.
    @Test func `each series carries the minute and one interval before it, at the interval in force`() async throws {
        let provider = ScriptedProvider(table: GlanceTable.laptop)
        await provider.record(MeterSample.cpu(0.2, at: Fix.at(-100)))
        await Self.calmMinute(provider)
        let glance = Self.glance(provider)
        await glance.feed.open()
        let model = try #require(glance.feed.model)
        let cpu = try #require(model.tiles.first.map(GlanceTileText.metrics)?.first)
        #expect(cpu.series.points.first?.time == Fix.at(0))
        #expect(cpu.series.points.count == 61)
        // Read before Glance opened: judged at the slower of the source's two intervals.
        #expect(cpu.series.readInterval == 5)
        let battery = try #require(model.tiles.last.map(GlanceTileText.metrics)?.first)
        #expect(battery.series.readInterval == 60)
    }

    // MARK: - After Glance opens

    /// A reading taken before Glance opened is judged at its source's slower interval until the first read after it,
    /// so a source that Glance has just begun to watch does not flash "No reading" before its first faster read.
    @Test func `until the first read after Glance opens, a reading is judged at the slower interval`() async {
        let provider = ScriptedProvider(table: GlanceTable.laptop)
        await provider.record(MeterSample.cpu(0.3, at: Fix.at(59)))
        let glance = Self.glance(provider)
        await glance.feed.open()
        // Four seconds after a read at one second: judged at five seconds, it stands.
        glance.clock.set(Fix.at(63))
        await glance.feed.refresh()
        #expect(glance.feed.model.map(GlanceTileText.shown)?.first == "30%")
        // A read after Glance opened is judged at one second: three seconds later it no longer stands.
        await provider.record(MeterSample.cpu(0.4, at: Fix.at(64)))
        glance.clock.set(Fix.at(67).addingTimeInterval(0.5))
        await glance.feed.refresh()
        #expect(glance.feed.model.map(GlanceTileText.shown)?.first == "No reading")
        glance.clock.set(Fix.at(66).addingTimeInterval(0.5))
        await glance.feed.refresh()
        #expect(glance.feed.model.map(GlanceTileText.shown)?.first == "40%")
    }

    // MARK: - Status and meter

    @Test func `the header says vitals are live, and that the Mac is offline only when it reads not connected`() async {
        let provider = ScriptedProvider(table: GlanceTable.laptop)
        await Self.calmMinute(provider)
        let glance = Self.glance(provider)
        await glance.feed.open()
        #expect(glance.feed.model?.status == GlanceStatus(sentence: "Vitals are live.", detail: nil))
        await provider.record(MetricSample(source: MeterSources.network, time: Fix.at(61), readings: [
            MetricID(NetworkMetrics.connectivity): .known(Double(NetworkConnectivity.notConnected.rawValue)),
        ]))
        glance.clock.set(Fix.at(61).addingTimeInterval(0.01))
        await glance.feed.refresh()
        #expect(glance.feed.model?.status == GlanceStatus(sentence: "Vitals are live.", detail: "This Mac is offline."))
        #expect(glance.feed.model?.status.sentence == GlanceStatusText.sentence)
    }

    @Test func `the header's meter is the menu bar's picture, unlit before the first`() async {
        let provider = ScriptedProvider(table: GlanceTable.laptop)
        let lit = Self.glance(provider, meter: MeterPicture(cpu: 3, memory: 1, network: 4, agents: 0))
        await lit.feed.open()
        #expect(lit.feed.model?.meter == MeterPicture(cpu: 3, memory: 1, network: 4, agents: 0))
        let none = Self.glance(provider, meter: nil)
        await none.feed.open()
        #expect(none.feed.model?.meter == MeterPicture(cpu: 0, memory: 0, network: 0, agents: 0))
    }

    // MARK: - Open and closed

    @Test func `nothing is built before Glance opens or after it closes`() async {
        let provider = ScriptedProvider(table: GlanceTable.laptop)
        await Self.calmMinute(provider)
        let glance = Self.glance(provider)
        await glance.feed.refresh()
        #expect(glance.feed.model == nil)
        #expect(glance.feed.modelsBuilt == 0)
        await glance.feed.open()
        #expect(glance.feed.isOpen)
        #expect(glance.feed.modelsBuilt == 1)
        glance.feed.close()
        #expect(!glance.feed.isOpen)
        #expect(glance.feed.model == nil)
        await glance.feed.refresh()
        #expect(glance.feed.modelsBuilt == 1)
    }

    @Test func `while open, the model is built again at each refresh, and only while open`() async throws {
        let provider = ScriptedProvider(table: GlanceTable.laptop)
        await Self.calmMinute(provider)
        let glance = Self.glance(provider, refresh: .milliseconds(10))
        await glance.feed.open()
        while glance.feed.modelsBuilt < 4 {
            try await Task.sleep(for: .milliseconds(5))
        }
        glance.feed.close()
        let built = glance.feed.modelsBuilt
        try await Task.sleep(for: .milliseconds(100))
        #expect(glance.feed.modelsBuilt == built)
    }

    /// The clock has not moved and nothing new was read: the same model, and the view is not told again.
    @Test func `the same model is not assigned again`() async {
        let provider = ScriptedProvider(table: GlanceTable.laptop)
        await Self.calmMinute(provider)
        let glance = Self.glance(provider)
        await glance.feed.open()
        await glance.feed.refresh()
        await glance.feed.refresh()
        #expect(glance.feed.modelsBuilt == 3)
        #expect(glance.feed.modelChanges == 1)
    }

    @Test func `the four tiles' sources are asked to be watched while Glance is open, and nothing after`() async {
        let provider = ScriptedProvider(table: GlanceTable.laptop)
        let glance = Self.glance(provider)
        await glance.feed.open()
        await glance.feed.refresh()
        glance.feed.close()
        glance.feed.close()
        #expect(glance.watched.asked == [GlanceAttentionTests.withBattery, []])
    }
}
