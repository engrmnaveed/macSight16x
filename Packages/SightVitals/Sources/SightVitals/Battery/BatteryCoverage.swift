// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Which battery metrics a Mac can give, worked out from what its battery publishes.
enum BatteryCoverage {
    /// The metrics every battery of Apple's gives, from the keys the header says such a battery publishes: charge,
    /// state and the two times. Reported on their own when the first request for capabilities could not look
    /// (it was cancelled, or a read ahead of it was stuck), so the next read decides.
    static let promised: [MetricName: Coverage] = [
        BatteryMetric.charge: .exact,
        BatteryMetric.state: .exact,
        BatteryMetric.timeToEmpty: .exact,
        BatteryMetric.timeToFull: .exact,
    ]

    /// The coverage of each metric for a Mac with this battery and this registry entry, `nil` when it has none.
    ///
    /// The keys the header says Apple's batteries publish give charge, state and the two times. The others are covered
    /// only when their keys were there when the battery was asked: current and health in the documented interface,
    /// cycles in the registry entry, voltage and maximum capacity in either. The header promises voltage, but Apple's
    /// batteries do not all publish it.
    static func coverage(
        of battery: PowerSourceDescription,
        registry: BatteryRegistrySnapshot?
    ) -> [MetricName: Coverage] {
        let figures = BatteryFigures(battery: battery, registry: registry)
        var coverage = promised
        if battery.milliamperes != nil {
            coverage[BatteryMetric.current] = .exact
        }
        if figures.millivolts != nil {
            coverage[BatteryMetric.voltage] = .exact
        }
        if battery.publishesHealth {
            coverage[BatteryMetric.health] = .exact
        }
        if figures.capacities != nil {
            coverage[BatteryMetric.maximumCapacity] = .exact
        }
        if figures.cycleCount != nil {
            coverage[BatteryMetric.cycles] = .exact
        }
        return coverage
    }
}
