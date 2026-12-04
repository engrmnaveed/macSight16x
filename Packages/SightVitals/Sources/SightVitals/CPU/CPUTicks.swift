// SPDX-License-Identifier: Apache-2.0

/// One core's time in each state since the Mac started, as the kernel counts it.
///
/// From `host_processor_info` with `PROCESSOR_CPU_LOAD_INFO` (`<mach/processor_info.h>`). The unit is a tick of
/// 1/100 s (the kernel's `hz`, `kern.clockrate`), not a Mach time unit, and time asleep is not counted:
/// docs/engineering/vitals/cpu.md says how that was checked. The counters are 32 bits wide and wrap.
struct CPUTicks: Sendable, Codable, Hashable {
    /// Ticks spent running code in user mode.
    var user: UInt32
    /// Ticks spent running code in the kernel.
    var system: UInt32
    /// Ticks spent idle.
    var idle: UInt32
    /// Ticks spent running low-priority code in user mode. Zero on every Mac measured, even under a niced load.
    var nice: UInt32
}
