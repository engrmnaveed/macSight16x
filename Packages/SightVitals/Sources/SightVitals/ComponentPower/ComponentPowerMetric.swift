// SPDX-License-Identifier: Apache-2.0

/// The names of the component power source and of every metric it reads, all in watts
/// (docs/engineering/vitals/component-power.md).
///
/// Each is an average over at least five seconds, and is covered only on a Mac that counts the energy of that part.
public enum ComponentPowerMetric {
    /// The power of the parts of the Mac's chip, and of its memory.
    public static let source: MetricSourceID = "component.power"

    /// The power the processor uses, all its cores together.
    public static let cpu: MetricName = "component.power.cpu"

    /// The power the Neural Engine uses. Zero while nothing uses it.
    public static let neural: MetricName = "component.power.neural"

    /// The power the memory uses.
    public static let memory: MetricName = "component.power.memory"
}
