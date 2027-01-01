// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// What the CPU detail shows at one moment (B17), read as the overview's panels are (docs/engineering/views.md §11).
///
/// - **Usage, user and system time** are the page's three lines: each value now from the sampler's recent readings,
///   each chart from `SystemChart` with its note. The view names the peak from usage's chart.
/// - **The cores** are those the sampler has read in the last hour by now, in the kernel's order (their index), at most
///   as many as the detail draws, each with its recent readings: one not read now says it has no reading, never zero,
///   and before any is read there are none, which the view reads as not read yet. A core that stops being read keeps
///   its place for the hour.
/// - **The load averages** over 1, 5 and 15 minutes, and **the core count and the boot time** from the CPU's facts,
///   unknown until read.
/// - **The table** is the overview's (`SystemProcessLists`), under the same rule of age.
/// - Nothing dated after "now" is used, as in the overview. A CPU the provider does not have cannot read.
extension SystemReadings {
    /// The load averages' metrics, in the order the detail shows them.
    static let loadAverages = [CPUMetric.loadOneMinute, CPUMetric.loadFiveMinutes, CPUMetric.loadFifteenMinutes]

    /// The CPU detail, from its three lines as the chart draws them.
    func cpuDetail(lines: [SystemLine: SystemMetricLine]) async -> CPUDetail {
        let line = { (kind: SystemLine) in lines[kind] ?? .notAnswered(kind.unit) }
        let shown = SystemRoute.cpu.lines.reduce(into: [SystemLine: SystemMetricLine]()) { $0[$1] = line($1) }
        let facts: Observed<CPUFacts>
        let loads: [VitalMetric]
        let cores: [VitalMetric]
        if sources.contains(CPUFacts.source) {
            let cpu = reader(CPUFacts.source)
            let cpuGaps = await gaps(cpu)
            var read: [VitalMetric] = []
            for name in Self.loadAverages {
                await read.append(metric(cpu, MetricID(name), .load, gaps: cpuGaps))
            }
            loads = read
            cores = await coreMetrics(cpu, gaps: cpuGaps)
            facts = Task.isCancelled ? .unknown(.notReported) : await provider.facts(CPUFacts.self)
        } else {
            let unavailable = VitalMetric(unit: .load, availability: .unavailable(nil), series: .empty)
            loads = Array(repeating: unavailable, count: Self.loadAverages.count)
            cores = []
            facts = .unknown(.notCovered)
        }
        return CPUDetail(
            now: now,
            range: range,
            usage: line(.cpuUsage),
            user: line(.cpuUser),
            system: line(.cpuSystem),
            cores: cores,
            loadAverages: loads,
            coreCount: facts.flatMap(\.logicalCores),
            bootTime: facts.flatMap(\.bootTime),
            topUsers: lists.map(\.table),
            isCollecting: isCollecting(shown)
        )
    }

    /// Each core's usage the sampler has read in the last hour by now, in the kernel's order, at most as many as the
    /// detail draws: only those are read. A core whose only readings are dated after now is not one yet, as when the
    /// next wakeup's first read is recorded while this detail is built.
    private func coreMetrics(_ cpu: SourceReader, gaps: [ObservationGap]) async -> [VitalMetric] {
        guard !Task.isCancelled else { return [] }
        let read = await provider.metrics(of: CPUFacts.source)
        let indices = read.compactMap { metric -> Int? in
            guard metric.name == CPUMetric.coreUsage, case let .index(index)? = metric.instance, index >= 0 else {
                return nil
            }
            return index
        }
        var cores: [VitalMetric] = []
        for index in indices.sorted() {
            guard !Task.isCancelled, cores.count < CPUDetail.maximumCores else { break }
            let core = MetricID(CPUMetric.coreUsage, instance: .index(index))
            let recent = await cpu.points(core).prefix { $0.time <= now }
            if recent.isEmpty {
                guard !Task.isCancelled else { break }
                // Not read lately: a core only if it was read in the hour by now, so it keeps its place.
                let hour = await provider.points(of: core, since: now.addingTimeInterval(-SystemTails.hour))
                guard let first = hour.first, first.time <= now else { continue }
            }
            cores.append(cpu.metric(core.name, .fraction, points: Array(recent), gaps: gaps))
        }
        return cores
    }
}

private extension Observed {
    /// The fact a known value holds, itself `Observed`; the same reason when the value is not known.
    func flatMap<Fact>(_ fact: (Value) -> Observed<Fact>) -> Observed<Fact> {
        switch self {
        case let .known(value): fact(value)
        case let .unknown(reason): .unknown(reason)
        }
    }
}
