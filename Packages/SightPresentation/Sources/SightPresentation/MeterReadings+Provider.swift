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

    /// The three sources: what the sampler reads every second while the meter can be seen, unless a person chose the
    /// slower pace (`MeterPace`).
    public static let all: Set<MetricSourceID> = [cpu, memory, network]

    /// The rows of the meter that these light, which are the ones Settings lists. The agents' row is lit from elsewhere
    /// (`MeterFeed.countAgents(by:)`), and joins them once the app gives the meter that count.
    public static let rows: Set<MeterRow> = [.cpu, .memory, .network]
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
        let longest = MeterSources.all.map { capabilities[$0].map(SourceReader.slowest) ?? 0 }.max() ?? 0
        let since = now().addingTimeInterval(-(longest + VitalSeries.holdSlack + 1))
        let source = { (id: MetricSourceID) in
            SourceReader(
                provider: provider,
                id: id,
                capabilities: capabilities[id],
                isWatched: watch.isWatched,
                watchedSince: watch.since,
                since: since
            )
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
}
