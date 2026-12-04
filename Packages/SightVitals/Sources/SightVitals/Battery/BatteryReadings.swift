// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Turns one read of the power sources into readings. Pure: no system call, no clock.
///
/// Every figure is the system's own at the moment of the read; none is a rate, so none needs the previous read. A
/// figure that does not apply now, such as the time to empty while the Mac charges, is `.unknown(.notReported)`, as
/// is one macOS is still estimating: the state metric says which. Only metrics the coverage table lists are returned.
enum BatteryReadings {
    /// The readings of one snapshot, limited to the metrics in `coverage`. Empty when the snapshot has no battery.
    static func readings(from snapshot: PowerSourcesSnapshot, coverage: [MetricName: Coverage]) -> MetricReadings {
        guard let battery = snapshot.battery else { return [:] }
        var readings: MetricReadings = [:]
        func record(_ name: MetricName, _ value: Observed<Double>, instance: MetricInstance? = nil) {
            guard coverage[name, default: .unavailable] != .unavailable else { return }
            readings[MetricID(name, instance: instance)] = value
        }

        let state = state(of: battery)
        record(BatteryMetric.charge, share(battery.currentCapacity, of: battery.maxCapacity))
        record(BatteryMetric.state, state.map { Double($0.rawValue) })
        record(BatteryMetric.timeToEmpty, seconds(battery.minutesToEmpty, whileIn: .onBattery, state: state))
        record(BatteryMetric.timeToFull, seconds(battery.minutesToFull, whileIn: .charging, state: state))
        record(BatteryMetric.health, observed(battery.health.map { Double($0.rawValue) }))
        record(BatteryMetric.maximumCapacity, maximumCapacity(of: battery))
        record(BatteryMetric.current, observed(battery.milliamperes.map { Double($0) / 1000 }))
        record(BatteryMetric.voltage, observed(battery.millivolts.flatMap { $0 >= 0 ? Double($0) / 1000 : nil }))
        record(BatteryMetric.supply, observed(snapshot.supply.map { Double($0.rawValue) }))
        record(BatteryMetric.adapterPower, snapshot.adapter?.ratedPower ?? .unknown(.notReported))
        let lowPowerMode: LowPowerMode = snapshot.isLowPowerModeEnabled ? .enabled : .disabled
        record(BatteryMetric.lowPowerMode, .known(Double(lowPowerMode.rawValue)))

        // An accessory is named by the system. Two with the same name would share an instance, so the first is kept.
        for accessory in snapshot.accessories {
            guard let name = accessory.name else { continue }
            let id = MetricID(BatteryMetric.accessoryCharge, instance: .named(name))
            guard readings[id] == nil else { continue }
            record(
                BatteryMetric.accessoryCharge,
                share(accessory.currentCapacity, of: accessory.maxCapacity),
                instance: .named(name)
            )
        }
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

    /// A capacity as a share of another, or not reported when either is missing or the share is outside 0 to 1.
    private static func share(_ part: Int?, of whole: Int?) -> Observed<Double> {
        guard let part, let whole, whole > 0, part >= 0, part <= whole else { return .unknown(.notReported) }
        return .known(Double(part) / Double(whole))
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

    /// The full charge capacity as a share of the design capacity. A new battery can hold a little more than its
    /// design capacity; that is shown as a whole share, 1, as macOS shows it as 100%.
    private static func maximumCapacity(of battery: PowerSourceDescription) -> Observed<Double> {
        guard let nominal = battery.nominalCapacity, let design = battery.designCapacity, design > 0, nominal >= 0
        else { return .unknown(.notReported) }
        return .known(min(Double(nominal) / Double(design), 1))
    }

    private static func observed(_ value: Double?) -> Observed<Double> {
        value.map { .known($0) } ?? .unknown(.notReported)
    }
}
