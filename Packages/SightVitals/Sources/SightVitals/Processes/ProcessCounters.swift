// SPDX-License-Identifier: Apache-2.0

import SightCore

/// One process's counters as one pass read them: totals since the process started, and its footprint now.
struct ProcessCounters: Sendable, Hashable {
    /// The process: its pid and when it started.
    let key: ProcessKey
    /// The name the kernel keeps for the process. Untrusted.
    let name: Observed<ObservedString>
    /// The executable's path. Untrusted.
    let path: Observed<ObservedString>
    /// The app bundle on that path, or `nil` when there is none.
    let app: AppBundle?
    /// User and system CPU time since the process started, in nanoseconds.
    let cpuTime: UInt64
    /// Physical memory footprint now, in bytes.
    let footprint: UInt64
    /// Bytes read since the process started.
    let diskRead: UInt64
    /// Bytes written since the process started.
    let diskWritten: UInt64
    /// The CPU's energy since the process started, in nanojoules.
    let energy: UInt64
    /// When the process started, in Mach absolute time: the clock of `ProcessPassTime.absolute`.
    let started: UInt64
}
