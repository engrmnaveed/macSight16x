// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// The overview's Sensors and GPU panels (B16), whose sources macOS does not document (`docs/decisions.md` #42).
///
/// - **Each figure is judged by `UndocumentedFigure`**: on its way for 31 seconds, then without a reading, and after a
///   minute watched without one that can be right unavailable, which hides its row, and its panel when nothing else is
///   left.
/// - **The fans** are said to be none only when their source says that this Mac has none: a source that has found fans
///   has the facts of one at least. Before it has answered, or with no such source, nothing is said of them.
/// - **The power of the parts** is read, and so shown, only at a depth that shows it (`SystemRoute.showsPartPower`).
///   And only once its source has said which parts it has: a Mac can give none, so nothing is promised before.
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
        guard !Task.isCancelled, sources.contains(FanMetric.source) else { return .notReadYet }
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
            var speeds: [VitalMetric] = []
            for fan in facts.fans {
                let speed = MetricID(FanMetric.speed, instance: .index(fan.index))
                await speeds.append(undocumented(speed, .revolutions, of: FanMetric.source))
            }
            return .speeds(speeds)
        }
    }

    /// The power of the three parts, each a mean of its last figures and judged as one figure is; `nil` at a depth that
    /// does not show it, and until its source has answered. A part the source does not cover is unavailable.
    private func partPower() async -> SystemPartPower? {
        let source = ComponentPowerMetric.source
        guard showsPartPower, sources.contains(source), let answer = capabilities[source] else { return nil }
        let average = PartPowerAverage(
            interval: answer.rule.whileWatched / .seconds(1),
            watchedSince: watches[source]?.since,
            now: now
        )
        return await average.made(
            processor: asRead(MetricID(ComponentPowerMetric.cpu), .watts, of: source),
            memory: asRead(MetricID(ComponentPowerMetric.memory), .watts, of: source),
            neuralEngine: asRead(MetricID(ComponentPowerMetric.neural), .watts, of: source)
        )
    }

    // MARK: - One figure

    /// A metric read from the provider and judged; unavailable when the provider does not have its source.
    private func undocumented(_ metric: MetricID, _ unit: VitalUnit, of source: MetricSourceID) async -> VitalMetric {
        guard sources.contains(source) else {
            return VitalMetric(unit: unit, availability: .unavailable(nil), series: .empty)
        }
        return await judged(asRead(metric, unit, of: source), of: source)
    }

    private func asRead(_ metric: MetricID, _ unit: VitalUnit, of source: MetricSourceID) async -> VitalMetric {
        let reader = reader(source)
        return await self.metric(reader, metric, unit, gaps: gaps(reader))
    }

    /// A line whose value now is judged. Its chart hides with it, and otherwise keeps every reading it has.
    private func judged(_ line: SystemMetricLine, of source: MetricSourceID) -> SystemMetricLine {
        SystemMetricLine(now: judged(line.now, of: source), history: line.history, note: line.note)
    }

    private func judged(_ metric: VitalMetric, of source: MetricSourceID) -> VitalMetric {
        UndocumentedFigure.judged(metric, watchedSince: watches[source]?.since, at: now)
    }
}
