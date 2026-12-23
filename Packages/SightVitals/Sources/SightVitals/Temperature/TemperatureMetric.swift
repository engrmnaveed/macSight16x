// SPDX-License-Identifier: Apache-2.0

/// The names of the temperature source and of every metric it reads, all in degrees Celsius
/// (docs/engineering/vitals/temperature.md).
///
/// Each is covered only on a Mac that has sensors named for that part, and the hottest of all on one that has any.
public enum TemperatureMetric {
    /// The Mac's temperature sensors.
    public static let source: MetricSourceID = "temperature"

    /// The hottest of every sensor the source reads. It is not the hottest place in the Mac: others were seen hotter
    /// (docs/engineering/vitals/temperature.md §1).
    public static let hottest: MetricName = "temperature.hottest"

    /// The hottest of the sensors macOS numbers without saying where they sit. It is not the processor's temperature,
    /// and nothing shown may say that it is.
    public static let sensorsHottest: MetricName = "temperature.sensors.hottest"

    /// The average of the same sensors.
    public static let sensorsAverage: MetricName = "temperature.sensors.average"

    /// The hottest of the battery's sensors.
    public static let battery: MetricName = "temperature.battery"

    /// The internal SSD's sensor.
    public static let ssd: MetricName = "temperature.ssd"
}
