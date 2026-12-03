// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// CPU time and wakeups of this process while doing `work` every `interval` seconds.
/// CPU time comes from `proc_pid_rusage` (user plus system time of the probe's own process).
struct CostResult {
    let interval: Double
    let elapsed: Double
    let passes: Int
    let cpuSeconds: Double
    let wallPerPassMean: Double
    let wallPerPassP95: Double
    let wakeups: Double
    let energyNanojoules: Double
    /// CPU seconds used by the serving daemon over the same time, when readable.
    let daemonCPUSeconds: Double?
    let daemonStatus: String

    var cpuPerPass: Double { passes == 0 ? 0 : cpuSeconds / Double(passes) }
    var shareOfCore: Double { elapsed > 0 ? cpuSeconds / elapsed : 0 }
    var wakeupsPerSecond: Double { elapsed > 0 ? wakeups / elapsed : 0 }
    var milliwatts: Double { elapsed > 0 ? energyNanojoules / elapsed / 1_000_000 : 0 }

    static func measure(interval: Double, seconds: Double, daemon: String? = nil, work: () -> Void) -> CostResult {
        let daemonPID = daemon.flatMap { pid(named: $0) }
        let daemonBefore = daemonPID.flatMap { rusage(of: $0) }
        let before = OwnUsage.now()
        let origin = monotonicSeconds()
        var passTimes: [Double] = []
        var tick = 0
        while true {
            let due = origin + Double(tick) * interval
            let now = monotonicSeconds()
            if due > now { Thread.sleep(forTimeInterval: due - now) }
            if monotonicSeconds() - origin >= seconds { break }
            let start = monotonicSeconds()
            work()
            passTimes.append(monotonicSeconds() - start)
            tick += 1
        }
        let elapsed = monotonicSeconds() - origin
        let after = OwnUsage.now()
        var daemonSeconds: Double?
        var daemonStatus = ""
        if let daemon {
            if daemonPID == nil {
                daemonStatus = "\(daemon) not running"
            } else if let daemonBefore, let daemonPID, let daemonAfter = rusage(of: daemonPID) {
                let units = Double(daemonAfter.ri_user_time + daemonAfter.ri_system_time)
                    - Double(daemonBefore.ri_user_time + daemonBefore.ri_system_time)
                daemonSeconds = units * RusageUnits.nanosecondsPerUnit / 1e9
                daemonStatus = "\(daemon) readable"
            } else {
                daemonStatus = "\(daemon) refused (runs under another account)"
            }
        }
        return CostResult(
            interval: interval,
            elapsed: elapsed,
            passes: passTimes.count,
            cpuSeconds: (after.cpuNanoseconds - before.cpuNanoseconds) / 1e9,
            wallPerPassMean: passTimes.mean,
            wallPerPassP95: passTimes.percentile(0.95),
            wakeups: Double(after.wakeups &- before.wakeups),
            energyNanojoules: Double(after.energyNanojoules &- before.energyNanojoules),
            daemonCPUSeconds: daemonSeconds,
            daemonStatus: daemonStatus
        )
    }

    func print(label: String) {
        Out.section(label)
        Out.row("run", String(format: "%.0f s, %d reads", elapsed, passes))
        Out.row("wall time per read, mean", milliseconds(wallPerPassMean))
        Out.row("wall time per read, 95th percentile", milliseconds(wallPerPassP95))
        Out.row("CPU time per read (probe process)", milliseconds(cpuPerPass))
        Out.row("CPU, share of one core", String(format: "%.3f%%", 100 * shareOfCore))
        Out.row("wakeups per second", String(format: "%.2f", wakeupsPerSecond))
        Out.row("energy billed to the probe", String(format: "%.2f mW", milliwatts))
        if !daemonStatus.isEmpty {
            if let daemonCPUSeconds {
                Out.row("serving daemon CPU, share of one core", String(format: "%.3f%%", 100 * daemonCPUSeconds / elapsed))
            } else {
                Out.row("serving daemon CPU", daemonStatus)
            }
        }
    }
}

/// `cost`: polling cost of each source at one-second and five-second intervals.
enum CostCommand {
    static func run(_ options: Options) {
        let seconds = options.double("seconds", default: 60)
        let intervals = options.values["interval"].flatMap(Double.init).map { [$0] } ?? [1.0, 5.0]
        ListCommand.printMachine()
        let baseline = CostResult.measure(interval: 1, seconds: min(seconds, 20)) {}
        baseline.print(label: "idle baseline: wake every 1 s, read nothing")
        for source in selectedSources(options) {
            Out.section("\(source.id): \(source.interface)")
            if let failure = source.open() {
                Out.row("status", "unavailable: \(failure)")
                continue
            }
            let readings = source.sample().count
            Out.row("readings per read", readings)
            if !source.costNote.isEmpty { Out.row("note", source.costNote) }
            for interval in intervals {
                let result = CostResult.measure(interval: interval, seconds: seconds, daemon: source.servingDaemon) {
                    _ = source.sample()
                }
                result.print(label: "\(source.id), read every \(Int(interval)) s")
            }
        }
    }
}
