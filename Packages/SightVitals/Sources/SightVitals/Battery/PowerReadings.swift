// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Turns one read of the power sources into the power source's readings. Pure: no system call, no clock.
///
/// The adapter's rating with no adapter connected is `.unknown(.notReported)`; `power.supply` says why. Only metrics
/// the coverage table lists are returned.
enum PowerReadings {
    /// The readings of one snapshot, limited to the metrics in `coverage`.
    static func readings(from snapshot: PowerSourcesSnapshot, coverage: [MetricName: Coverage]) -> MetricReadings {
        var readings: MetricReadings = [:]
        func record(_ name: MetricName, _ value: Observed<Double>, instance: MetricInstance? = nil) {
            guard coverage[name, default: .unavailable] != .unavailable else { return }
            readings[MetricID(name, instance: instance)] = value
        }

        record(PowerMetric.supply, snapshot.supply.map { .known(Double($0.rawValue)) } ?? .unknown(.notReported))
        record(PowerMetric.adapterRating, snapshot.adapter?.ratedPower ?? .unknown(.notReported))
        record(PowerMetric.draw, draw(milliwatts: snapshot.batteryRegistry?.systemLoadMilliwatts))
        let lowPowerMode: LowPowerMode = snapshot.isLowPowerModeEnabled ? .enabled : .disabled
        record(PowerMetric.lowPowerMode, .known(Double(lowPowerMode.rawValue)))

        // A UPS is named by the system. Two with the same name would share an instance, so the first is kept; one with
        // no name cannot be told apart from another, so it is left out.
        for ups in snapshot.upsSources {
            guard let name = ups.name else { continue }
            let id = MetricID(PowerMetric.upsCharge, instance: .named(name))
            guard readings[id] == nil else { continue }
            record(PowerMetric.upsCharge, ups.charge, instance: .named(name))
        }
        return readings
    }

    /// The power drawn, in watts. A Mac that is on draws something, so none is a missing figure, not a reading, as is
    /// one too large for the formatters to show: the key is undocumented, and its unit is the one spike S2 saw in
    /// the same dictionary.
    private static func draw(milliwatts: Int?) -> Observed<Double> {
        guard let milliwatts, milliwatts > 0 else { return .unknown(.notReported) }
        let watts = Double(milliwatts) / 1000
        return SightFormatter.isPlausiblePower(watts) ? .known(watts) : .unknown(.notReported)
    }
}
