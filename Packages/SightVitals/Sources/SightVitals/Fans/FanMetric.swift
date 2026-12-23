// SPDX-License-Identifier: Apache-2.0

/// The names of the fan source and of the metric it reads (docs/engineering/vitals/fans.md).
public enum FanMetric {
    /// The Mac's fans.
    public static let source: MetricSourceID = "fans"

    /// How fast a fan turns, in revolutions per minute. Zero is a fan that has stopped, as fans do while the Mac is
    /// cool. One instance per fan, by its number from 0. Which fan is on which side is not known.
    public static let speed: MetricName = "fans.speed"
}
