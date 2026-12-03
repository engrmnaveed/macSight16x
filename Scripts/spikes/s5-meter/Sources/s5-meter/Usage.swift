// SPDX-License-Identifier: Apache-2.0

import Darwin

/// Resource use of this process at one moment.
struct UsageSnapshot: Sendable {
    /// Monotonic wall time, nanoseconds.
    let wall: UInt64
    /// User plus system CPU time, microseconds, from `getrusage`.
    let cpuMicroseconds: UInt64
    /// From `proc_pid_rusage` (documented in <libproc.h>), for this process only.
    let energyNanojoules: UInt64
    let idleWakeups: UInt64
    let interruptWakeups: UInt64
    let instructions: UInt64
    let cycles: UInt64

    static func now() -> UsageSnapshot {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let cpu = UInt64(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) * 1_000_000
            + UInt64(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec)

        var info = rusage_info_v6()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in
                proc_pid_rusage(getpid(), RUSAGE_INFO_V6, rebound)
            }
        }
        let ok = status == 0
        return UsageSnapshot(
            wall: clock_gettime_nsec_np(CLOCK_UPTIME_RAW),
            cpuMicroseconds: cpu,
            energyNanojoules: ok ? info.ri_energy_nj : 0,
            idleWakeups: ok ? info.ri_pkg_idle_wkups : 0,
            interruptWakeups: ok ? info.ri_interrupt_wkups : 0,
            instructions: ok ? info.ri_instructions : 0,
            cycles: ok ? info.ri_cycles : 0
        )
    }
}

/// The difference between two snapshots.
struct UsageDelta: Sendable {
    let seconds: Double
    let cpuMilliseconds: Double
    let energyMillijoules: Double
    let idleWakeups: UInt64
    let interruptWakeups: UInt64
    let instructions: UInt64

    init(from start: UsageSnapshot, to end: UsageSnapshot) {
        seconds = Double(end.wall &- start.wall) / 1e9
        cpuMilliseconds = Double(end.cpuMicroseconds &- start.cpuMicroseconds) / 1000
        energyMillijoules = Double(end.energyNanojoules &- start.energyNanojoules) / 1e6
        idleWakeups = end.idleWakeups &- start.idleWakeups
        interruptWakeups = end.interruptWakeups &- start.interruptWakeups
        instructions = end.instructions &- start.instructions
    }

    /// Share of one core, in percent.
    var corePercent: Double {
        seconds > 0 ? cpuMilliseconds / (seconds * 1000) * 100 : 0
    }

    /// Average power billed to the process, in milliwatts.
    var milliwatts: Double {
        seconds > 0 ? energyMillijoules / seconds : 0
    }

    var wakeupsPerSecond: Double {
        seconds > 0 ? Double(idleWakeups + interruptWakeups) / seconds : 0
    }
}

/// CPU time of the calling thread, nanoseconds.
func threadCPUNanoseconds() -> UInt64 {
    clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
}
