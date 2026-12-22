// SPDX-License-Identifier: Apache-2.0

/// The names of the power source and of every metric it reads (docs/engineering/vitals/battery.md).
///
/// Every metric is about the Mac as a whole and has no instance, except `upsCharge`, whose instance is the name the
/// system reported for the UPS.
public enum PowerMetric {
    /// Where the Mac's power comes from, on any Mac, with or without a battery.
    public static let source: MetricSourceID = "power"

    /// Where the Mac draws its power from, as a `PowerSupply` raw value.
    public static let supply: MetricName = "power.supply"

    /// The connected power adapter's rated power, in watts: what it can give, not what is drawn.
    public static let adapterRating: MetricName = "power.adapter.rating"

    /// The power the whole Mac draws, in watts, as far as the key's name says: Apple does not publish its meaning. Only
    /// on a Mac with a battery whose registry entry publishes it; the figure there changes about once a minute.
    public static let draw: MetricName = "power.draw"

    /// Whether Low Power Mode is on, as a `LowPowerMode` raw value.
    public static let lowPowerMode: MetricName = "power.lowpowermode"

    /// The charge of a UPS that identifies itself to macOS, as a share from 0 to 1. The instance is the name the
    /// system reported for it.
    public static let upsCharge: MetricName = "power.ups.charge"
}
