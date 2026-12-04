// SPDX-License-Identifier: Apache-2.0

/// The names of the battery source and of every metric it reads (docs/engineering/vitals/battery.md).
///
/// Every metric is about the Mac's own battery and has no instance, except `accessoryCharge`, whose instance is the
/// name the system reported for the accessory.
public enum BatteryMetric {
    /// The battery and power source.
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

    /// The battery's full charge capacity as a share of its design capacity, from 0 to 1. Only where the power
    /// source publishes both.
    public static let maximumCapacity: MetricName = "battery.capacity.maximum"

    /// The battery's current, in amperes, signed as the power source reports it. Only where it publishes it.
    public static let current: MetricName = "battery.current"

    /// The battery's voltage, in volts. Only where the power source publishes it.
    public static let voltage: MetricName = "battery.voltage"

    /// Where the Mac draws its power from, as a `PowerSupply` raw value.
    public static let supply: MetricName = "battery.supply"

    /// The connected power adapter's rated power, in watts: what it can give, not what is drawn.
    public static let adapterPower: MetricName = "battery.adapter.power"

    /// Whether Low Power Mode is on, as a `LowPowerMode` raw value.
    public static let lowPowerMode: MetricName = "battery.lowpowermode"

    /// The charge of another power source in the list, such as a Bluetooth accessory or a UPS, as a share from 0 to
    /// 1. The instance is the name the system reported for it.
    public static let accessoryCharge: MetricName = "battery.accessory.charge"
}
