// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// `table`: one Markdown table for the tested Mac, ready to paste into the S2 report.
/// It describes the Mac by model family, chip and macOS version only.
enum TableCommand {
    static func run(_ options: Options) {
        let seconds = options.double("seconds", default: 60)
        let machine = MachineDescription.current()
        let sources = selectedSources(options)
        FileHandle.standardError.write(Data(
            "Measuring \(sources.count) sources, about \(Int(seconds * 2) * sources.count / 60 + 1) min.\n".utf8
        ))
        let baseline = CostResult.measure(interval: 1, seconds: min(seconds, 20)) {}

        var rows: [String] = []
        var details: [String] = []
        var fans = "not read"
        for source in sources {
            FileHandle.standardError.write(Data("  \(source.id)\n".utf8))
            let inventory = Inventory.take(source)
            if let smc = source as? SMCSource, inventory.failure == nil {
                fans = smc.fanCount().map { "\($0), from the SMC key FNum (undocumented)" } ?? "the SMC has no FNum key"
            }
            guard inventory.failure == nil else {
                rows.append(row(source, readings: "unavailable: \(inventory.failure ?? "")", costs: nil))
                continue
            }
            let costs = [1.0, 5.0].map { interval in
                CostResult.measure(interval: interval, seconds: seconds, daemon: source.servingDaemon) {
                    _ = source.sample()
                }
            }
            let readings = "\(inventory.readings.count) (\(inventory.countsByCategory)); "
                + "\(inventory.changed) changed in 1 s"
            rows.append(row(source, readings: readings, costs: costs))
            for cost in costs {
                details.append("| `\(source.id)` | \(Int(cost.interval)) s | \(cost.passes) | "
                    + milliseconds(cost.wallPerPassMean) + " | " + milliseconds(cost.wallPerPassP95) + " | "
                    + milliseconds(cost.cpuPerPass) + " | " + String(format: "%.3f%%", 100 * cost.shareOfCore) + " | "
                    + String(format: "%.2f", cost.wakeupsPerSecond) + " | " + String(format: "%.2f mW", cost.milliwatts)
                    + " |")
            }
        }

        let date = ISO8601DateFormatter.string(from: Date(), timeZone: .gmt, formatOptions: [.withFullDate])
        print("### \(machine.family), \(machine.chip), \(machine.macOS)")
        print("")
        print("Cores: \(machine.coreLevels.joined(separator: ", ")). Battery: \(machine.hasBattery ? "yes" : "no"). "
            + "Fans: \(fans).")
        print("Measured on \(date) with `s2-probe table --seconds \(Int(seconds))`. "
            + "CPU is the probe's own process from `proc_pid_rusage`, as a share of one core. "
            + String(format: "Idle baseline (waking every second, reading nothing): %.3f%%.", 100 * baseline.shareOfCore))
        print("")
        print("| Source | Interface | Documented | Needs | Readings | CPU per read | Every 1 s | Every 5 s | Notes |")
        print("|---|---|---|---|---|---|---|---|---|")
        rows.forEach { print($0) }
        print("")
        print("Cost detail. Wall and CPU time per read; share of one core over the run; wakeups and energy are")
        print("what `proc_pid_rusage` bills to the probe, including its idle wakeups.")
        print("")
        print("| Source | Every | Reads | Wall per read, mean | Wall, 95th percentile | CPU per read | "
            + "Share of a core | Wakeups per second | Energy |")
        print("|---|---|---|---|---|---|---|---|---|")
        details.forEach { print($0) }
    }

    private static func row(_ source: SensorSource, readings: String, costs: [CostResult]?) -> String {
        let documented = switch source.documentation {
        case .documented: "Yes"
        case .partly: "Partly: call yes, keys no"
        case .undocumented: "**No**"
        }
        var notes: [String] = []
        if !source.costNote.isEmpty { notes.append(source.costNote) }
        var perRead = "—"
        var oneSecond = "—"
        var fiveSeconds = "—"
        if let costs, costs.count == 2 {
            perRead = milliseconds(costs[0].cpuPerPass)
            oneSecond = String(format: "%.3f%%", 100 * costs[0].shareOfCore)
            fiveSeconds = String(format: "%.3f%%", 100 * costs[1].shareOfCore)
            if let daemon = costs[0].daemonCPUSeconds {
                notes.append(String(format: "daemon at 1 s: %.3f%%", 100 * daemon / costs[0].elapsed))
            } else if !costs[0].daemonStatus.isEmpty {
                notes.append(costs[0].daemonStatus)
            }
        }
        let cells = [
            "`\(source.id)`", source.interface, documented, source.needs, readings,
            perRead, oneSecond, fiveSeconds, notes.joined(separator: "; "),
        ]
        return "| " + cells.map { $0.replacingOccurrences(of: "|", with: "/") }.joined(separator: " | ") + " |"
    }
}
