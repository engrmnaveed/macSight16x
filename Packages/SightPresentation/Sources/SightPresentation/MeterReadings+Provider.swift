// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// The sources the meter's rows are read from, and the metrics it reads of each.
public enum MeterSources {
    /// CPU: `cpu.usage`.
    public static let cpu = CPUFacts.source

    /// Memory: `memory.used.share` and `memory.pressure`.
    public static let memory = MemoryFacts.source

    /// Network: `network.received.rate` and `network.sent.rate`.
    public static let network = NetworkMetrics.source

    /// The three sources: what the sampler reads every second while the meter can be seen.
    public static let all: Set<MetricSourceID> = [cpu, memory, network]
}

/// Whether the meter's sources are watched, and since when, which sets how long a reading stands for now.
struct MeterWatch: Sendable, Equatable {
    /// Whether the sampler reads the meter's sources at their faster interval.
    var isWatched: Bool

    /// When they were last set to be watched, on the provider's clock, or `nil` when they are not watched.
    var since: Date?

    /// Nobody watches the meter's sources.
    static let background = MeterWatch(isWatched: false, since: nil)
}

extension MeterReadings {
    /// The meter's readings now, read from a provider: each row's metrics with their newest points and their source's
    /// gaps, availability from the capabilities, and each series' interval as `VitalsMapping.readInterval` says.
    ///
    /// "Now" is read after the points, so every point the provider gave is at or before it.
    static func read(
        from provider: any VitalsProvider,
        watch: MeterWatch,
        now: @Sendable () -> Date
    ) async -> MeterReadings {
        let capabilities = await provider.capabilities()
        // The newest reading of a source read every few seconds and the slack it is held for; points older than that
        // cannot stand for now. The longest interval of the three sources' rules is used for all of them.
        let longest = MeterSources.all.map { capabilities[$0].map(Self.slowest) ?? 0 }.max() ?? 0
        let since = now().addingTimeInterval(-(longest + VitalSeries.holdSlack + 1))
        let source = { (id: MetricSourceID) in
            SourceReader(provider: provider, id: id, capabilities: capabilities[id], watch: watch, since: since)
        }
        let cpu = source(MeterSources.cpu)
        let memory = source(MeterSources.memory)
        let network = source(MeterSources.network)
        let cpuGaps = await cpu.gaps()
        let memoryGaps = await memory.gaps()
        let networkGaps = await network.gaps()
        let usage = await cpu.metric(CPUMetric.usage, .fraction, gaps: cpuGaps)
        let share = await memory.metric(MemoryMetric.usedShare, .fraction, gaps: memoryGaps)
        let pressure = await memory.metric(MemoryMetric.pressure, .fraction, gaps: memoryGaps)
        let received = await network.metric(NetworkMetrics.receivedRate, .bytesPerSecond, gaps: networkGaps)
        let sent = await network.metric(NetworkMetrics.sentRate, .bytesPerSecond, gaps: networkGaps)
        let readAt = now()
        return MeterReadings(
            now: readAt,
            cpu: usage,
            memory: share,
            memoryPressure: VitalsMapping.memoryPressure(
                pressure.series,
                availability: pressure.availability,
                at: readAt
            ),
            received: received,
            sent: sent
        )
    }

    /// The slower of a source's two intervals, in seconds.
    private static func slowest(_ capabilities: SourceCapabilities) -> TimeInterval {
        (capabilities.rule.otherwise ?? capabilities.rule.whileWatched) / .seconds(1)
    }
}

/// Reads one source's metrics from a provider for the meter.
private struct SourceReader {
    let provider: any VitalsProvider
    let id: MetricSourceID
    let capabilities: SourceCapabilities?
    let watch: MeterWatch
    let since: Date

    func gaps() async -> [ObservationGap] {
        await provider.gaps(of: id, since: since)
    }

    /// A metric with its points since `since`, the source's gaps, availability and interval. The unit of a state such
    /// as pressure is only a carrier: its series is mapped to words, never shown as a number.
    func metric(_ name: MetricName, _ unit: VitalUnit, gaps: [ObservationGap]) async -> VitalMetric {
        let points = await provider.points(of: MetricID(name), since: since)
        let interval = capabilities.map {
            VitalsMapping.readInterval(
                rule: $0.rule,
                isWatched: watch.isWatched,
                newestReadAt: points.last?.time,
                watchedSince: watch.since
            )
        }
        return VitalMetric(
            unit: unit,
            availability: VitalsMapping.availability(of: name, in: capabilities),
            series: VitalSeries(readInterval: interval, points: points.map(VitalsMapping.point), gaps: gaps)
        )
    }
}
