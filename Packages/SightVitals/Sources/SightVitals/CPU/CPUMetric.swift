// SPDX-License-Identifier: Apache-2.0

/// The metrics the CPU source gives, with their units. docs/engineering/vitals/cpu.md says where each comes from.
///
/// A share is a fraction from 0 to 1 of the time in the interval since the source's previous read: of all cores'
/// time for the whole machine, of one core's time for a core, of its cores' time for a level. User, system and idle
/// add up to 1, and usage is user plus system.
public enum CPUMetric {
    /// Share of all cores' time spent running code, in user mode or in the kernel. Fraction 0 to 1. No instance.
    public static let usage: MetricName = "cpu.usage"
    /// Share of all cores' time spent in user mode, low-priority ("nice") time included. Fraction 0 to 1. No instance.
    public static let user: MetricName = "cpu.user"
    /// Share of all cores' time spent in the kernel. Fraction 0 to 1. No instance.
    public static let system: MetricName = "cpu.system"
    /// Share of all cores' time spent idle. Fraction 0 to 1. No instance.
    public static let idle: MetricName = "cpu.idle"

    /// Share of one core's time spent running code. Fraction 0 to 1. Instance: `.index(n)`, the core's position from 0
    /// in the system's list of processors.
    public static let coreUsage: MetricName = "cpu.core.usage"
    /// Share of one core's time spent in user mode, nice time included. Fraction 0 to 1. Instance: the core's index.
    public static let coreUser: MetricName = "cpu.core.user"
    /// Share of one core's time spent in the kernel. Fraction 0 to 1. Instance: the core's index.
    public static let coreSystem: MetricName = "cpu.core.system"
    /// Share of one core's time spent idle. Fraction 0 to 1. Instance: the core's index.
    public static let coreIdle: MetricName = "cpu.core.idle"

    /// Share of the time of one kind of core spent running code. Fraction 0 to 1. Instance: `.index(n)`, the
    /// performance level, where 0 is the highest-performance kind of core. Given only where the source can tell which
    /// core is of which kind.
    public static let levelUsage: MetricName = "cpu.level.usage"
    /// Share of the time of one kind of core spent in user mode, nice time included. Fraction 0 to 1. Instance: the
    /// performance level.
    public static let levelUser: MetricName = "cpu.level.user"
    /// Share of the time of one kind of core spent in the kernel. Fraction 0 to 1. Instance: the performance level.
    public static let levelSystem: MetricName = "cpu.level.system"
    /// Share of the time of one kind of core spent idle. Fraction 0 to 1. Instance: the performance level.
    public static let levelIdle: MetricName = "cpu.level.idle"

    /// Threads running or waiting to run, averaged by the kernel over the last minute. Not a whole number. No instance.
    public static let loadOneMinute: MetricName = "cpu.load.1m"
    /// Threads running or waiting to run, averaged by the kernel over the last five minutes. No instance.
    public static let loadFiveMinutes: MetricName = "cpu.load.5m"
    /// Threads running or waiting to run, averaged by the kernel over the last fifteen minutes. No instance.
    public static let loadFifteenMinutes: MetricName = "cpu.load.15m"
}
