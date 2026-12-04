// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The machine's busy CPU time that no process read accounts for.
///
/// It is the busy time of every core, from the ticks read in the same two passes, less the CPU time of each process
/// whose rate is known. So it holds the time of the processes the reader may not measure (root's and the system
/// accounts'), of the person's own processes that started or ended between the two passes or whose counter went
/// backwards, and the kernel's own time.
enum ProcessCPUBalance {
    /// The unattributed CPU in cores, or unknown when there is no interval, the ticks are missing, a core came or
    /// went, or a core's counter went backwards.
    ///
    /// Ticks are whole hundredths of a second, so each core's busy time can be off by up to one tick at each end. A
    /// remainder below zero by no more than `tolerance` is that rounding and reads as zero; any further below, the
    /// figures disagree and the remainder is unknown.
    static func unattributed(
        from old: Observed<[CPUTicks]>?,
        to new: Observed<[CPUTicks]>,
        attributed: Double,
        isContinuous: Bool
    ) -> Observed<Double> {
        guard isContinuous,
              case let .known(oldTicks)? = old,
              case let .known(newTicks) = new,
              !newTicks.isEmpty,
              oldTicks.count == newTicks.count
        else { return .unknown(.notReported) }
        var delta = TickDelta.zero
        for (before, after) in zip(oldTicks, newTicks) {
            guard let step = TickDelta(from: before, to: after) else { return .unknown(.notReported) }
            delta += step
        }
        guard delta.total > 0 else { return .unknown(.notReported) }
        let cores = Double(newTicks.count)
        let busy = Double(delta.busy) / Double(delta.total) * cores
        let remainder = busy - attributed
        if remainder >= 0 {
            return .known(remainder)
        }
        return -remainder <= tolerance(cores: newTicks.count, totalTicks: delta.total) ? .known(0) :
            .unknown(.notReported)
    }

    /// One tick on every core, in cores, over an interval of `totalTicks` ticks summed across `cores` cores.
    static func tolerance(cores: Int, totalTicks: UInt64) -> Double {
        guard totalTicks > 0 else { return 0 }
        return Double(cores) * Double(cores) / Double(totalTicks)
    }
}
