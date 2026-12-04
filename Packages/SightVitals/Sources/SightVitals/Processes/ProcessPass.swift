// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What one pass over the process list read: the counters of each process it could read, how many it could not, and
/// the machine's CPU ticks read in the same pass.
struct ProcessPass: Sendable {
    /// Whose processes the reader could measure.
    let scope: ProcessUsageScope
    /// The processes read.
    let processes: [ProcessCounters]
    /// How many listed processes the system would not let the reader measure.
    let notReadable: Int
    /// How many listed processes ended before they could be read.
    let exited: Int
    /// Every core's CPU ticks, read just before the processes, or unknown when the system did not give them.
    let coreTicks: Observed<[CPUTicks]>
    /// When the pass began, taken with the ticks.
    let time: ProcessPassTime

    /// The pass's counts.
    var coverage: ProcessCoverage {
        ProcessCoverage(read: processes.count, notReadable: notReadable, exited: exited)
    }
}
