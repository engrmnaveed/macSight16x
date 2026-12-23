// SPDX-License-Identifier: Apache-2.0

/// The names of the temperature source and of every metric it reads, all in degrees Celsius
/// (docs/engineering/vitals/temperature.md).
///
/// Each is covered only on a Mac that has sensors named for that part.
public enum TemperatureMetric {
    /// The Mac's temperature sensors.
    public static let source: MetricSourceID = "temperature"

    /// The hottest of the sensors on the chip's die. They are not named by core or by unit, so this is not the
    /// processor's temperature alone.
    public static let die: MetricName = "temperature.die"

    /// The average of the sensors on the chip's die.
    public static let dieAverage: MetricName = "temperature.die.average"

    /// The hottest of the battery's sensors.
    public static let battery: MetricName = "temperature.battery"

    /// The internal SSD's sensor.
    public static let ssd: MetricName = "temperature.ssd"
}
