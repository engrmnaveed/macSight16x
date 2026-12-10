// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// What Glance's strip shows at one moment, read from a provider (docs/engineering/views.md §6.4): one tile each for
/// CPU, memory and the network, and a fourth, the battery or, on a Mac without one, the free space of the startup
/// volume; and whether the Mac is connected, for the second line of the header.
struct GlanceReadings {
    /// The moment the readings stand for: read after the points, so every point is at or before it.
    let now: Date

    /// The tiles, left to right.
    let tiles: [GlanceVitalsTile]

    /// Whether the Mac has a usable network path now, or `nil` when there is no current reading to say.
    let connectivity: NetworkConnectivity?

    /// The fourth tile's source, which Glance asks to be watched while open.
    let fourthSource: MetricSourceID

    /// The fourth tile's source: the battery, unless the battery says this Mac has none; then disk space. A battery
    /// that has not answered yet keeps its tile, which says it has not read anything yet.
    static func fourthSource(battery: SourceCapabilities?) -> MetricSourceID {
        battery?.unavailableReason == .hardwareAbsent ? DiskSpaceMetrics.source : BatteryMetric.source
    }

    /// Reads the tiles from a provider. Each series holds the minute the sparkline draws, plus its source's slower
    /// interval and the slack before it, so a source read rarely still has a line from the left edge. Every source is
    /// watched while Glance is open; a reading taken before `openedAt` is judged at the slower interval until the
    /// first one after it, so a value does not read as too old in the second after Glance opens.
    static func read(
        from provider: any VitalsProvider,
        now: @Sendable () -> Date,
        openedAt: Date
    ) async -> GlanceReadings {
        let capabilities = await provider.capabilities()
        let fourth = fourthSource(battery: capabilities[BatteryMetric.source])
        let start = now()
        let source = { (id: MetricSourceID) in
            let window = GlanceVitalsModel.sparklineSpan
                + (capabilities[id].map(SourceReader.slowest) ?? 0) + VitalSeries.holdSlack + 1
            return SourceReader(
                provider: provider,
                id: id,
                capabilities: capabilities[id],
                isWatched: true,
                watchedSince: openedAt,
                since: start.addingTimeInterval(-window)
            )
        }
        let cpu = source(MeterSources.cpu)
        let memory = source(MeterSources.memory)
        let network = source(MeterSources.network)
        let usage = await cpu.metric(CPUMetric.usage, .fraction, gaps: cpu.gaps())
        let share = await memory.metric(MemoryMetric.usedShare, .fraction, gaps: memory.gaps())
        let networkGaps = await network.gaps()
        let received = await network.metric(NetworkMetrics.receivedRate, .bytesPerSecond, gaps: networkGaps)
        let sent = await network.metric(NetworkMetrics.sentRate, .bytesPerSecond, gaps: networkGaps)
        // A state, not a number: the unit only carries it to `VitalsMapping.connectivity`.
        let connected = await network.metric(NetworkMetrics.connectivity, .fraction, gaps: networkGaps)
        let fourthTile = if fourth == BatteryMetric.source {
            await battery(source(BatteryMetric.source))
        } else {
            await disk(source(DiskSpaceMetrics.source))
        }
        let readAt = now()
        return GlanceReadings(
            now: readAt,
            tiles: [
                GlanceVitalsTile(kind: .cpu, content: .single(usage)),
                GlanceVitalsTile(kind: .memory, content: .single(share)),
                GlanceVitalsTile(kind: .network, content: .receivedAndSent(received: received, sent: sent)),
                fourthTile,
            ],
            connectivity: VitalsMapping.connectivity(
                connected.series,
                availability: connected.availability,
                at: readAt
            ),
            fourthSource: fourth
        )
    }

    /// The battery's charge.
    private static func battery(_ battery: SourceReader) async -> GlanceVitalsTile {
        let charge = await battery.metric(BatteryMetric.charge, .fraction, gaps: battery.gaps())
        return GlanceVitalsTile(kind: .battery, content: .single(charge))
    }

    /// The startup volume's free space as Finder shows it, with a line of that space as a share of the volume's
    /// capacity (views.md §1). Before the volumes are read it has read nothing yet; with no startup volume among
    /// them, it cannot be read.
    private static func disk(_ disk: SourceReader) async -> GlanceVitalsTile {
        let availability = VitalsMapping.availability(of: DiskSpaceMetrics.available, in: disk.capabilities)
        let empty = { (availability: VitalAvailability) in
            GlanceVitalsTile(kind: .disk, content: .valueWithLine(
                value: VitalMetric(unit: .bytes, availability: availability, series: .empty),
                line: VitalMetric(unit: .fraction, availability: availability, series: .empty)
            ))
        }
        guard availability == .available else { return empty(availability) }
        let startup: DiskVolume
        switch await disk.provider.facts(DiskSpaceFacts.self) {
        case .unknown(.notReported):
            return empty(.available)
        case .unknown(.notCovered):
            return empty(.unavailable(nil))
        case let .known(facts):
            guard let volume = facts.volumes.first(where: { $0.isStartup == .known(true) }) else {
                return empty(.unavailable(nil))
            }
            startup = volume
        }
        let gaps = await disk.gaps()
        let free = await disk.points(MetricID(DiskSpaceMetrics.available, instance: startup.instance))
        let total = await disk.points(MetricID(DiskSpaceMetrics.total, instance: startup.instance))
        let value = disk.metric(DiskSpaceMetrics.available, .bytes, points: free, gaps: gaps)
        let line = disk.metric(DiskSpaceMetrics.total, .fraction, points: shares(free, of: total), gaps: gaps)
        return GlanceVitalsTile(kind: .disk, content: .valueWithLine(value: value, line: line))
    }

    /// Free space as a share of capacity, read by read: both from the same read, so at the same time. Where either
    /// is unknown, or the capacity is not above zero, the share is unknown too, and the line breaks there.
    static func shares(_ free: [MetricPoint], of total: [MetricPoint]) -> [MetricPoint] {
        let totals = Dictionary(total.map { ($0.time, $0.value) }) { first, _ in first }
        return free.map { point in
            let share: Observed<Double> = switch (point.value, totals[point.time]) {
            case let (.known(free), .known(total)?) where total > 0 && total.isFinite:
                .known(free / total)
            case let (.unknown(reason), _), let (.known, .unknown(reason)?):
                .unknown(reason)
            case (.known, _):
                .unknown(.notReported)
            }
            return MetricPoint(time: point.time, value: share)
        }
    }
}
