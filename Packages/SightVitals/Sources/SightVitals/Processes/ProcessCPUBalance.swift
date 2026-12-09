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
    /// The ticks are not exact: they are whole hundredths of a second, and on the measured Mac they fell short of the
    /// wall clock in every interval, more under load (docs/engineering/vitals/processes.md §4.3). Busy cores are a
    /// share of all ticks, so the shortfall lowers them only if the missing time was busy, and rounding goes either
    /// way. A remainder below zero by no more than `tolerance` is taken for that error and reads as zero; any further
    /// below, the figures disagree and the remainder is unknown. No remainder below zero was seen when measured.
    static func unattributed(
        from old: Observed<[CPUTicks]>?,
        to new: Observed<[CPUTicks]>,
        attributed: Double,
        isContinuous: Bool
    ) -> Observed<Double> {
        guard isContinuous, let busy = busy(from: old, to: new) else { return .unknown(.notReported) }
        let remainder = busy.cores - attributed
        if remainder >= 0 {
            return .known(remainder)
        }
        let allowed = tolerance(cores: busy.coreCount, totalTicks: busy.totalTicks)
        return -remainder <= allowed ? .known(0) : .unknown(.notReported)
    }

    /// The machine's busy cores between two reads of the ticks, with how many cores and how many ticks in all, or
    /// `nil` when a read is missing, a core came or went, a counter went backwards, or no tick passed.
    static func busy(from old: Observed<[CPUTicks]>?, to new: Observed<[CPUTicks]>) -> BusyCores? {
        guard case let .known(oldTicks)? = old,
              case let .known(newTicks) = new,
              !newTicks.isEmpty,
              oldTicks.count == newTicks.count
        else { return nil }
        var delta = TickDelta.zero
        for (before, after) in zip(oldTicks, newTicks) {
            guard let step = TickDelta(from: before, to: after) else { return nil }
            delta += step
        }
        guard delta.total > 0 else { return nil }
        let cores = Double(delta.busy) / Double(delta.total) * Double(newTicks.count)
        return BusyCores(cores: cores, coreCount: newTicks.count, totalTicks: delta.total)
    }

    /// The machine's busy cores over an interval, and what they were worked out from.
    struct BusyCores {
        let cores: Double
        let coreCount: Int
        let totalTicks: UInt64
    }

    /// How far the ticks were seen to fall short of the wall clock, in cores for each core: at most 0.017 under a load
    /// that switched often, 0.006 on a quiet Mac (docs/engineering/vitals/processes.md §4.3). As a bound on the error
    /// of the busy cores it assumes all the missing time was busy: plausible, since the shortfall grows with load, but
    /// not shown.
    static let shortfallPerCore = 0.02

    /// How far below zero a remainder may be and still read as zero, in cores, over an interval of `totalTicks` ticks
    /// summed across `cores` cores: the larger of one tick on every core (rounding) and the shortfall the ticks were
    /// measured to have.
    static func tolerance(cores: Int, totalTicks: UInt64) -> Double {
        guard totalTicks > 0 else { return 0 }
        let rounding = Double(cores) * Double(cores) / Double(totalTicks)
        return max(rounding, shortfallPerCore * Double(cores))
    }
}
