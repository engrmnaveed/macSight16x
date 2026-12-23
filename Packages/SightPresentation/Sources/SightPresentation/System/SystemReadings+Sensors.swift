// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// The overview's Sensors and GPU panels (B16), whose sources macOS does not document (`docs/decisions.md` #42).
///
/// - **Each figure is judged by `UndocumentedFigure`**: watched for a minute without one that can be right, it is
///   unavailable, which hides its row, and its panel when nothing else is left.
/// - **The fans** are said to be none only when their source says that this Mac has none. Before it has answered, or
///   with no such source, nothing is said of them.
/// - **The power of the parts** is read, and so shown, only at a depth that shows it (`SystemRoute.showsPartPower`).
extension SystemReadings {
    /// The Sensors panel, from its line as the chart draws it; `nil` when the provider reads neither temperatures nor
    /// fans.
    func sensors(_ hottest: SystemMetricLine) async -> SystemSensorsPanel? {
        guard sources.contains(TemperatureMetric.source) || sources.contains(FanMetric.source) else { return nil }
        return await SystemSensorsPanel(
            hottest: judged(hottest, of: TemperatureMetric.source),
            ssd: undocumented(MetricID(TemperatureMetric.ssd), .celsius, of: TemperatureMetric.source),
            battery: undocumented(MetricID(TemperatureMetric.battery), .celsius, of: TemperatureMetric.source),
            otherSensors: undocumented(
                MetricID(TemperatureMetric.sensorsHottest),
                .celsius,
                of: TemperatureMetric.source
            ),
            fans: fans(),
            power: partPower()
        )
    }

    /// The GPU panel, from its line as the chart draws it; `nil` when the provider does not read the GPU.
    func gpu(_ usage: SystemMetricLine) -> SystemGPUPanel? {
        guard sources.contains(GPUMetric.source) else { return nil }
        return SystemGPUPanel(usage: judged(usage, of: GPUMetric.source))
    }

    /// Each fan's speed, in the order the Mac numbers them, or why there is none.
    private func fans() async -> SystemFans {
        guard sources.contains(FanMetric.source) else { return .notReadYet }
        switch VitalsMapping.availability(of: FanMetric.speed, in: capabilities[FanMetric.source]) {
        case .notAnsweredYet: return .notReadYet
        case .unavailable(.notOnThisMac): return .noFans
        case .unavailable: return .notReported
        case .available: break
        }
        switch await provider.facts(FanFacts.self) {
        case .unknown(.notReported): return .notReadYet
        case .unknown(.notCovered): return .notReported
        case let .known(facts):
            guard !facts.fans.isEmpty else { return .noFans }
            var speeds: [VitalMetric] = []
            for fan in facts.fans {
                let speed = MetricID(FanMetric.speed, instance: .index(fan.index))
                await speeds.append(undocumented(speed, .revolutions, of: FanMetric.source))
            }
            return .speeds(speeds)
        }
    }

    /// The power of the three parts, each a mean of its last figures; `nil` at a depth that does not show it.
    private func partPower() async -> SystemPartPower? {
        let source = ComponentPowerMetric.source
        guard showsPartPower, sources.contains(source) else { return nil }
        return await PartPowerAverage.made(
            processor: undocumented(MetricID(ComponentPowerMetric.cpu), .watts, of: source),
            memory: undocumented(MetricID(ComponentPowerMetric.memory), .watts, of: source),
            neuralEngine: undocumented(MetricID(ComponentPowerMetric.neural), .watts, of: source),
            interval: capabilities[source].map { $0.rule.whileWatched / .seconds(1) } ?? 5,
            at: now
        )
    }

    // MARK: - One figure

    /// A metric read from the provider and judged; unavailable when the provider does not have its source.
    private func undocumented(_ metric: MetricID, _ unit: VitalUnit, of source: MetricSourceID) async -> VitalMetric {
        guard sources.contains(source) else {
            return VitalMetric(unit: unit, availability: .unavailable(nil), series: .empty)
        }
        let reader = reader(source)
        return await judged(self.metric(reader, metric, unit, gaps: gaps(reader)), of: source)
    }

    /// A line whose value now is judged: its chart goes with it.
    private func judged(_ line: SystemMetricLine, of source: MetricSourceID) -> SystemMetricLine {
        SystemMetricLine(now: judged(line.now, of: source), history: line.history, note: line.note)
    }

    private func judged(_ metric: VitalMetric, of source: MetricSourceID) -> VitalMetric {
        let watch = watches[source] ?? .background
        return UndocumentedFigure.judged(metric, watchedSince: watch.isWatched ? watch.since : nil, at: now)
    }
}
