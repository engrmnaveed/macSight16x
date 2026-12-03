// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// `cost`: CPU time, wakeups and energy of collecting at one-second and five-second intervals.
enum CostCommand {
    static func run(_ options: Options) {
        let seconds = options.double("seconds", default: 60)
        let source = options.values["source"] ?? "libproc"
        let withTable = options.has("with-process-table")
        Out.section("Cost of collecting, source: \(source)\(withTable ? " plus process table" : "")")
        Out.row("processes right now", LibProc.allPIDs().count)

        // An idle baseline, so the cost of merely being a sleeping process is known.
        measure(label: "idle baseline (sleep only)", interval: 1, seconds: min(seconds, 20)) {}

        switch source {
        case "statistics":
            guard let watcher = StatisticsWatcher() else {
                print("private statistics framework not available")
                return
            }
            watcher.refresh()
            for interval in [1.0, 5.0] {
                measure(label: "refresh every \(Int(interval)) s", interval: interval, seconds: seconds) {
                    watcher.refresh()
                }
            }
            Out.row("flows tracked at the end", watcher.snapshot().filter { $0.removedAt == nil }.count)
        default:
            var scanner = SocketScanner()
            for interval in [1.0, 5.0] {
                measure(label: "full pass every \(Int(interval)) s", interval: interval, seconds: seconds) {
                    for pid in LibProc.allPIDs() {
                        _ = scanner.scan(pid: pid)
                        if withTable { _ = LibProc.entry(pid) }
                    }
                }
            }
        }
    }

    private static func measure(label: String, interval: Double, seconds: Double, work: () -> Void) {
        let cpuBefore = ownCPUSeconds()
        let wakeBefore = ownWakeups()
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
        let cpu = ownCPUSeconds() - cpuBefore
        let wakeAfter = ownWakeups()
        let wakeups = Double(wakeAfter.packageIdle &- wakeBefore.packageIdle)
            + Double(wakeAfter.interrupt &- wakeBefore.interrupt)
        let energy = Double(wakeAfter.energyNanojoules &- wakeBefore.energyNanojoules)

        Out.section(label)
        Out.row("run", String(format: "%.0f s, %d passes", elapsed, passTimes.count))
        Out.row("pass wall time, mean", milliseconds(passTimes.mean))
        Out.row("pass wall time, 95th percentile", milliseconds(passTimes.percentile(0.95)))
        Out.row("CPU time per pass", milliseconds(passTimes.isEmpty ? 0 : cpu / Double(passTimes.count)))
        Out.row("CPU, share of one core", String(format: "%.3f%%", 100 * cpu / elapsed))
        Out.row("wakeups per second", String(format: "%.2f", wakeups / elapsed))
        Out.row("energy billed to the process", String(format: "%.2f mW", energy / elapsed / 1_000_000))
    }
}
