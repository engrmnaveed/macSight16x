// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Turns what the sensors gave into coverage and readings. Pure: no system call, no clock.
enum TemperatureReadings {
    /// What one read gave: for each part, every sensor the source counts on, with `nil` for one that gave nothing or is
    /// missing.
    typealias Values = [TemperaturePart: [Double?]]

    /// The coverage of each metric on a Mac with sensors for these parts.
    static func coverage(of parts: some Sequence<TemperaturePart>) -> [MetricName: Coverage] {
        var coverage: [MetricName: Coverage] = [:]
        for part in parts {
            for metric in metrics(of: part) {
                coverage[metric.name] = .exact
            }
        }
        return coverage
    }

    /// The readings of one read, limited to the metrics in `coverage`. A part whose sensors did not all answer is
    /// unknown, all of it: the one that is silent may be the hottest, and an average over fewer sensors is another
    /// figure.
    static func readings(from values: Values, coverage: [MetricName: Coverage]) -> MetricReadings {
        var readings: MetricReadings = [:]
        for part in TemperaturePart.allCases {
            let given = values[part] ?? []
            let known = given.compactMap(\.self)
            let isWhole = !known.isEmpty && known.count == given.count
            for metric in metrics(of: part) where coverage[metric.name, default: .unavailable] != .unavailable {
                readings[MetricID(metric.name)] = isWhole ? .known(metric.figure(known)) : .unknown(.notReported)
            }
        }
        return readings
    }

    /// The metrics of one part, and how each is made from its sensors' temperatures, of which there is at least one.
    private static func metrics(
        of part: TemperaturePart
    ) -> [(name: MetricName, figure: ([Double]) -> Double)] {
        switch part {
        case .unplaced: [(TemperatureMetric.sensorsHottest, hottest), (TemperatureMetric.sensorsAverage, average)]
        case .battery: [(TemperatureMetric.battery, hottest)]
        case .ssd: [(TemperatureMetric.ssd, hottest)]
        }
    }

    private static func hottest(_ values: [Double]) -> Double {
        values.reduce(-.infinity, max)
    }

    private static func average(_ values: [Double]) -> Double {
        values.reduce(0, +) / Double(values.count)
    }
}
