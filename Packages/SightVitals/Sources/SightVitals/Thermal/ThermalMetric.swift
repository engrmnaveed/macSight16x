// SPDX-License-Identifier: Apache-2.0

/// The names of the thermal source and of its one metric (docs/engineering/vitals/thermal.md).
public enum ThermalMetric {
    /// How heat affects the Mac, as macOS judges it.
    public static let source: MetricSourceID = "thermal"

    /// The Mac's thermal level, a state: the raw value of a `ThermalLevel`. Not a temperature.
    public static let level: MetricName = "thermal.level"
}
