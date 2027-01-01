// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The Sensors panel (B16, F7): one neutral line of the hottest sensor, the fans in the second line, and a row for each
/// figure that can be read.
///
/// Nothing here says "unavailable": a figure that cannot be read is left out, since it comes from an interface macOS
/// does not document (`docs/decisions.md` #42). The one exception is F7's sentence about the fans.
extension SystemPanelContext {
    func sensors(_ panel: SystemSensorsPanel) -> SystemPanelModel {
        let temperatures = [panel.hottest.now, panel.ssd, panel.battery, panel.otherSensors]
            .filter { !$0.isUnavailable }
        // With fans alone there is nothing to wait for: the panel is drawn because their speed is known.
        let state = temperatures.isEmpty ? SystemPanelModel.State.normal : state(temperatures.map(\.availability))
        let line = panel.hottest.now.isUnavailable ? nil : panel.hottest
        let value = line.map { readout($0.now) }
        let isHottest = value?.hasValue ?? false
        let fans = fansClause(panel.fans)
        let shown = [isHottest ? SystemText.hottest : nil, fans?.shown].compactMap(\.self)
        let spokenParts = [value?.spoken, isHottest ? SystemText.hottestSensor : nil, fans?.spoken].compactMap(\.self)
        let scale = SparklineScale.chart(by: line.map { [$0.drawn] } ?? [], in: window)
        var notes = notes(line.map { [(SystemText.hottest, $0)] } ?? [], state: state)
        notes.readingLine = line == nil ? nil : SystemText.readOnlyOnScreen
        if panel.fans == .notReported, !temperatures.isEmpty {
            notes.missingNote = SystemText.fansNotReported
        }
        return SystemPanelModel(
            id: .sensors,
            label: SystemText.sensors,
            state: state,
            header: SystemPanelModel.Header(
                value: value,
                detail: shown.isEmpty ? nil : shown.joined(separator: SystemText.clauseSeparator),
                help: isHottest ? SystemText.hottestSensorHelp : nil
            ),
            chart: SystemPanelModel.Chart(
                lines: line.map { [SystemChartLine(metric: $0.drawn, style: .neutral)] } ?? [],
                scale: scale
            ),
            notes: notes,
            spoken: spoken(
                SystemText.sensors,
                header: spokenParts,
                lines: line.map { [(SystemText.hottestSensor, $0)] } ?? [],
                scale: scale
            ),
            users: nil,
            readings: state == .loading ? .notRead : .rows(temperatureRows(panel) + fanRows(panel.fans)
                + powerRows(panel.power))
        )
    }

    // MARK: The second line

    /// What the second line says of the fans: the speed of the fastest, or that they are off when every one is. It
    /// says nothing while any fan's speed is not known now: the silent one may be the fastest, or the one that turns.
    private func fansClause(_ fans: SystemFans) -> (shown: String, spoken: String)? {
        guard case let .speeds(speeds) = fans, !speeds.isEmpty else { return nil }
        let known = speeds.compactMap { speed -> Double? in
            guard case let .value(reading) = speed.state(at: now) else { return nil }
            return speed.unit.value(of: reading)
        }
        guard known.count == speeds.count, let fastest = known.max() else { return nil }
        let isOne = speeds.count == 1
        guard fastest > 0 else {
            let words = isOne ? SystemText.fanOff : SystemText.fansOff
            return (words, words)
        }
        let shown = formatter.fanSpeed(revolutionsPerMinute: fastest)
        let spoken = formatter.spokenFanSpeed(revolutionsPerMinute: fastest)
        return isOne
            ? (SystemText.fan(shown), SystemText.fan(spoken))
            : (SystemText.fans(shown), SystemText.fans(spoken))
    }

    // MARK: The rows

    /// The named parts first, then the sensors macOS does not say the place of.
    private func temperatureRows(_ panel: SystemSensorsPanel) -> [SystemPanelModel.Reading] {
        [
            reading("ssd", SystemText.ssd, panel.ssd),
            reading("battery", SystemText.battery, panel.battery),
            reading("other", SystemText.otherSensors, panel.otherSensors),
        ].compactMap(\.self)
    }

    /// A row for each fan from 4×, by the number the Mac gives it: which side it is on is not known.
    private func fanRows(_ fans: SystemFans) -> [SystemPanelModel.Reading] {
        guard case let .speeds(speeds) = fans else { return [] }
        return fans.readable.compactMap { fan in
            let name = speeds.count == 1 ? SystemText.onlyFan : SystemText.fanName(formatter.count(fan.number))
            return reading("fan.\(fan.number)", name, fan.speed, depth: .detail)
        }
    }

    /// The power of three parts from 4×, each with how long it is an average over.
    private func powerRows(_ power: SystemPartPower?) -> [SystemPanelModel.Reading] {
        guard let power, power.averagedOver >= 1, power.averagedOver <= power.averagedOverAtMost,
              power.averagedOverAtMost < 3600
        else { return [] }
        let period = Period(
            words: SystemText.over(formatter.duration(.seconds(power.averagedOver))),
            longest: SystemText.over(formatter.duration(.seconds(power.averagedOverAtMost)))
        )
        return [
            reading("power.processor", SystemText.processor, power.processor, period: period, depth: .detail),
            reading("power.memory", SystemText.memory, power.memory, period: period, depth: .detail),
            reading("power.neural", SystemText.neuralEngine, power.neuralEngine, period: period, depth: .detail),
        ].compactMap(\.self)
    }

    /// How long a power is an average over: "over 10 seconds" so far, and the longest the words get.
    private struct Period {
        let words: String
        let longest: String
    }

    /// A row for a figure, or `nil` when it cannot be read. A power's row says its period, drawn and read, only beside
    /// a value: with none, no time is spoken of.
    private func reading(
        _ id: String,
        _ name: String,
        _ metric: VitalMetric,
        period: Period? = nil,
        depth: Depth = .glance
    ) -> SystemPanelModel.Reading? {
        guard !metric.isUnavailable else { return nil }
        let figure = readout(metric)
        return SystemPanelModel.Reading(
            id: id,
            name: name,
            caption: figure.hasValue ? period?.words : nil,
            captionRoom: period?.longest,
            figure: figure,
            spoken: SystemSpoken.reading(name: name, figure: figure, period: period?.words),
            depth: depth
        )
    }
}
