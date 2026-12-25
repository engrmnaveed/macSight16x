// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// Glance's fourth tile (docs/engineering/views.md §1, §6.4): the battery, or, on a Mac without one, the free space of
/// the startup volume as Finder shows it, with a line of that space as a share of the volume. Glance asks for its
/// source to be watched, beside those of the three tiles before it.
@Suite(.hangCeiling)
@MainActor
struct GlanceFourthTileTests {
    typealias Fix = Meter

    static let withDisk = MeterSources.all.union([DiskSpaceMetrics.source])

    @Test func `a Mac without a battery shows the startup volume's free space in its place`() async throws {
        let provider = ScriptedProvider(table: GlanceTable.desktop)
        await GlanceFeedTests.calmMinute(provider, battery: false)
        await provider.set(facts: GlanceTable.volumes)
        for second in stride(from: -60, through: 60, by: 10) {
            await provider.record(GlanceTable.diskSample(at: Fix.at(second), available: 412e9, total: 994e9))
        }
        let glance = GlanceFeedTests.glance(provider)
        await glance.feed.open()
        let model = try #require(glance.feed.model)
        #expect(model.tiles.map(\.kind) == [.cpu, .memory, .network, .disk])
        guard case let .valueWithLine(value, line) = model.tiles.last?.content else {
            Issue.record("The disk tile has a value and a line")
            return
        }
        #expect(value.unit == .bytes)
        #expect(value.state(at: model.now) == .value(412e9))
        #expect(line.unit == .fraction)
        #expect(line.state(at: model.now) == .value(412e9 / 994e9))
        #expect(GlanceTileText.shown(model).last == "412 GB")
        #expect(glance.watched.asked.last == Self.withDisk)
    }

    @Test func `the external volume is not the one shown`() async throws {
        let provider = ScriptedProvider(table: GlanceTable.desktop)
        await provider.set(facts: GlanceTable.volumes)
        await provider.record(GlanceTable.diskSample(at: Fix.at(60), available: 412e9, total: 994e9))
        await provider.record(GlanceTable.diskSample(
            at: Fix.at(60),
            available: 1e9,
            total: 2e12,
            instance: GlanceTable.external
        ))
        let glance = GlanceFeedTests.glance(provider)
        await glance.feed.open()
        #expect(try GlanceTileText.shown(#require(glance.feed.model)).last == "412 GB")
    }

    @Test func `with the volumes not read yet the disk reads not read yet, and with no startup volume unavailable`()
        async
    {
        let provider = ScriptedProvider(table: GlanceTable.desktop)
        await provider.setFacts(of: DiskSpaceMetrics.source, unknown: .notReported)
        let glance = GlanceFeedTests.glance(provider)
        await glance.feed.open()
        #expect(glance.feed.model.map(GlanceTileText.shown)?.last == "[not read yet]")
        // Only the external volume: the facts are in, and none is the startup volume.
        let external = GlanceTable.volumes.volumes.filter { $0.instance == GlanceTable.external }
        await provider.set(facts: DiskSpaceFacts(volumes: external))
        await glance.feed.refresh()
        #expect(glance.feed.model.map(GlanceTileText.shown)?.last == "Unavailable")
    }

    /// Free space against capacity read by read; where either is unknown or the capacity is not above zero, the
    /// line breaks there.
    @Test func `the disk's line is free space as a share of capacity, unknown where either is`() {
        let times = (0 ..< 4).map(Fix.at)
        let free: [MetricPoint] = [
            MetricPoint(time: times[0], value: .known(400)),
            MetricPoint(time: times[1], value: .unknown(.notReported)),
            MetricPoint(time: times[2], value: .known(400)),
            MetricPoint(time: times[3], value: .known(400)),
        ]
        let total: [MetricPoint] = [
            MetricPoint(time: times[0], value: .known(1000)),
            MetricPoint(time: times[1], value: .known(1000)),
            MetricPoint(time: times[2], value: .known(0)),
        ]
        let shares = GlanceReadings.shares(free, of: total).map(\.value)
        #expect(shares == [.known(0.4), .unknown(.notReported), .unknown(.notReported), .unknown(.notReported)])
    }

    @Test func `a battery that has not answered yet keeps its tile, and one the system cannot read says so`() async {
        var table = GlanceTable.laptop
        table[BatteryMetric.source] = nil
        let provider = ScriptedProvider(table: table)
        let glance = GlanceFeedTests.glance(provider)
        await glance.feed.open()
        #expect(glance.feed.model?.tiles.last?.kind == .battery)
        #expect(glance.watched.asked.last == GlanceAttentionTests.withBattery)
        await provider.set(.unavailable(.interfaceMissing), of: BatteryMetric.source)
        await glance.feed.refresh()
        #expect(glance.feed.model?.tiles.last?.kind == .battery)
        #expect(glance.feed.model.map(GlanceTileText.shown)?.last == "Unavailable")
        // Once it says the Mac has none, the disk takes its place, and the disk is watched instead.
        await provider.set(.unavailable(.hardwareAbsent), of: BatteryMetric.source)
        await glance.feed.refresh()
        #expect(glance.feed.model?.tiles.last?.kind == .disk)
        #expect(glance.watched.asked.last == Self.withDisk)
    }

    @Test func `the fourth tile's source is the battery unless the Mac has none`() {
        #expect(GlanceReadings.fourthSource(battery: nil) == BatteryMetric.source)
        #expect(GlanceReadings.fourthSource(battery: GlanceTable.laptop[BatteryMetric.source]) == BatteryMetric.source)
        #expect(GlanceReadings.fourthSource(battery: .unavailable(.interfaceMissing)) == BatteryMetric.source)
        #expect(GlanceReadings.fourthSource(battery: .unavailable(.hardwareAbsent)) == DiskSpaceMetrics.source)
    }
}
