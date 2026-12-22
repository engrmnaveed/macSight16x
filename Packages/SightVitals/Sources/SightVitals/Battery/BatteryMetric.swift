// SPDX-License-Identifier: Apache-2.0

/// The names of the battery source and of every metric it reads (docs/engineering/vitals/battery.md).
///
/// Every metric is about the Mac's own battery and has no instance.
public enum BatteryMetric {
    /// The Mac's own battery.
    public static let source: MetricSourceID = "battery"

    /// The battery's charge, as a share from 0 to 1: the power source's current capacity divided by its maximum.
    public static let charge: MetricName = "battery.charge"

    /// What the battery is doing, as a `BatteryState` raw value.
    public static let state: MetricName = "battery.state"

    /// The time until the battery is empty, in seconds, as macOS estimates it. Only while the Mac runs on its battery.
    public static let timeToEmpty: MetricName = "battery.time.empty"

    /// The time until the battery is full, in seconds, as macOS estimates it. Only while it charges.
    public static let timeToFull: MetricName = "battery.time.full"

    /// The battery's health or condition, as a `BatteryHealth` raw value. Only where the power source publishes it.
    public static let health: MetricName = "battery.health"

    /// The battery's full charge capacity as a share of its design capacity, from 0 to 1. Only where the power source,
    /// or else the battery's registry entry, publishes both.
    public static let maximumCapacity: MetricName = "battery.capacity.maximum"

    /// How many charge cycles the battery has been through. Only where the battery's registry entry publishes it.
    public static let cycles: MetricName = "battery.cycles"

    /// The battery's current, in amperes, signed as the power source reports it. Only where it publishes it.
    public static let current: MetricName = "battery.current"

    /// The battery's voltage, in volts. Only where the power source, or else the battery's registry entry, publishes
    /// it.
    public static let voltage: MetricName = "battery.voltage"
}
