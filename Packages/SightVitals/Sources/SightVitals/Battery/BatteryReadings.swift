// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Turns one read of the power sources into the battery's readings. Pure: no system call, no clock.
///
/// Every figure is the system's own at the moment of the read; none is a rate, so none needs the previous read. A
/// figure that does not apply now, such as the time to empty while the Mac charges, is `.unknown(.notReported)`, as
/// is one macOS is still estimating: the state metric says which. Only metrics the coverage table lists are returned.
enum BatteryReadings {
    /// The readings of one snapshot, limited to the metrics in `coverage`. Empty when the snapshot has no battery.
    static func readings(from snapshot: PowerSourcesSnapshot, coverage: [MetricName: Coverage]) -> MetricReadings {
        guard let battery = snapshot.battery else { return [:] }
        var readings: MetricReadings = [:]
        func record(_ name: MetricName, _ value: Observed<Double>) {
            guard coverage[name, default: .unavailable] != .unavailable else { return }
            readings[MetricID(name)] = value
        }

        let state = state(of: battery)
        let figures = BatteryFigures(battery: battery, registry: snapshot.batteryRegistry)
        record(BatteryMetric.charge, battery.charge)
        record(BatteryMetric.state, state.map { Double($0.rawValue) })
        record(BatteryMetric.timeToEmpty, seconds(battery.minutesToEmpty, whileIn: .onBattery, state: state))
        record(BatteryMetric.timeToFull, seconds(battery.minutesToFull, whileIn: .charging, state: state))
        record(BatteryMetric.health, observed(battery.health.map { Double($0.rawValue) }))
        record(BatteryMetric.maximumCapacity, maximumCapacity(figures.capacities))
        record(BatteryMetric.current, observed(battery.milliamperes.map { Double($0) / 1000 }))
        let volts = figures.millivolts.map { Double($0) / 1000 }
        record(BatteryMetric.voltage, observed(volts.flatMap { BatteryRanges.voltage.contains($0) ? $0 : nil }))
        let cycles = figures.cycleCount.flatMap { BatteryRanges.cycles.contains($0) ? Double($0) : nil }
        record(BatteryMetric.cycles, observed(cycles))
        return readings
    }

    /// What the battery is doing, from its power source state and its charging keys.
    static func state(of battery: PowerSourceDescription) -> Observed<BatteryState> {
        switch battery.powerState {
        case .battery:
            .known(.onBattery)
        case .external:
            switch (battery.isCharging, battery.isCharged) {
            case (true, _): .known(.charging)
            case (false, true), (nil, true): .known(.full)
            case (false, false), (false, nil): .known(.notCharging)
            case (nil, false), (nil, nil): .unknown(.notReported)
            }
        case .offLine, nil:
            .unknown(.notReported)
        }
    }

    /// A time in minutes as seconds, only in the state the header says it is valid in. Minus one means macOS is still
    /// estimating; any negative time is not reported.
    private static func seconds(
        _ minutes: Int?,
        whileIn valid: BatteryState,
        state: Observed<BatteryState>
    ) -> Observed<Double> {
        guard state == .known(valid), let minutes, minutes >= 0 else { return .unknown(.notReported) }
        return .known(Double(minutes) * 60)
    }

    /// The full charge capacity as a share of the design capacity.
    ///
    /// Unlike the charge, a share a little above 1 is not a fault: a new battery can hold more than its design
    /// capacity. Within the range it is reported as 1, as macOS shows such a battery at 100%. The charge drops a share
    /// above 1 (`PowerSourceDescription.charge`), because a charge above the maximum capacity is a fault in the data.
    /// Outside the range one of the two figures is not what it is taken for, and the share is not reported at all.
    private static func maximumCapacity(_ capacities: BatteryFigures.Capacities?) -> Observed<Double> {
        guard let capacities, capacities.design > 0 else { return .unknown(.notReported) }
        let share = Double(capacities.nominal) / Double(capacities.design)
        return BatteryRanges.maximumCapacity.contains(share) ? .known(min(share, 1)) : .unknown(.notReported)
    }

    private static func observed(_ value: Double?) -> Observed<Double> {
        value.map { .known($0) } ?? .unknown(.notReported)
    }
}
