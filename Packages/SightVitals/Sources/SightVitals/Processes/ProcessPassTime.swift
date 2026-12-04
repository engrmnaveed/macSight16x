// SPDX-License-Identifier: Apache-2.0

/// When a pass began, taken on the reader's side as the machine's ticks are read, so that rates divide each change
/// by the time between the two reads that made it, however late a pass ran.
struct ProcessPassTime: Sendable, Hashable {
    /// Mach absolute time (`mach_absolute_time`), which stops while the Mac sleeps. It is the clock a process's start
    /// time is on (`ri_proc_start_abstime`), so it tells which processes started after a pass.
    let absolute: UInt64
    /// Nanoseconds on a clock that keeps counting while the Mac sleeps (`CLOCK_MONOTONIC`), for the length of an
    /// interval.
    let continuous: UInt64

    /// Seconds from an earlier pass to this one, or `nil` when the clock did not move forward.
    func seconds(since earlier: ProcessPassTime) -> Double? {
        continuous > earlier.continuous ? Double(continuous - earlier.continuous) / 1e9 : nil
    }
}
