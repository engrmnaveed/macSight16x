// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Which battery metrics a Mac can give, worked out from what its battery publishes.
enum BatteryCoverage {
    /// How often the battery source asks to be read: every five seconds while watched, every minute otherwise.
    /// Charge and time remaining move by about a percent or a minute at a time, so reading them every second would
    /// show nothing new, and asks the power management daemon for nothing (docs/engineering/vitals/battery.md).
    static let rule = SamplingRule(whileWatched: .seconds(5), otherwise: .seconds(60))

    /// The coverage of each metric for a Mac with this battery.
    ///
    /// The keys the header says Apple's batteries publish give charge, state and the two times. Current, voltage,
    /// health and maximum capacity are covered only when this battery published their keys when it was asked: the
    /// header promises voltage, but Apple's batteries do not all publish it. Accessories come and go, so their charge
    /// is sampled.
    static func coverage(of battery: PowerSourceDescription) -> [MetricName: Coverage] {
        var coverage: [MetricName: Coverage] = [
            BatteryMetric.charge: .exact,
            BatteryMetric.state: .exact,
            BatteryMetric.timeToEmpty: .exact,
            BatteryMetric.timeToFull: .exact,
            BatteryMetric.supply: .exact,
            BatteryMetric.adapterPower: .exact,
            BatteryMetric.lowPowerMode: .exact,
            BatteryMetric.accessoryCharge: .sampled,
        ]
        if battery.milliamperes != nil {
            coverage[BatteryMetric.current] = .exact
        }
        if battery.millivolts != nil {
            coverage[BatteryMetric.voltage] = .exact
        }
        if battery.publishesHealth {
            coverage[BatteryMetric.health] = .exact
        }
        if battery.designCapacity != nil, battery.nominalCapacity != nil {
            coverage[BatteryMetric.maximumCapacity] = .exact
        }
        return coverage
    }
}
