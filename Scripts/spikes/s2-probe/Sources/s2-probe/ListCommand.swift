// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// The outcome of opening a source and reading it twice, one second apart.
struct Inventory {
    let source: SensorSource
    let failure: String?
    let openSeconds: Double
    let readings: [Reading]
    /// Readings whose value differed between the two reads.
    let changed: Int

    var countsByCategory: String {
        let counts = Category.allCases.compactMap { category -> String? in
            let count = readings.filter { $0.category == category }.count
            return count > 0 ? "\(category.rawValue) \(count)" : nil
        }
        return counts.isEmpty ? "none" : counts.joined(separator: ", ")
    }

    static func take(_ source: SensorSource) -> Inventory {
        let start = monotonicSeconds()
        let failure = source.open()
        let openSeconds = monotonicSeconds() - start
        guard failure == nil else {
            return Inventory(source: source, failure: failure, openSeconds: openSeconds, readings: [], changed: 0)
        }
        let first = source.sample()
        Thread.sleep(forTimeInterval: 1)
        let second = source.sample()
        var before: [String: Double] = [:]
        for reading in first {
            before["\(reading.category.rawValue)/\(reading.name)"] = reading.value
        }
        let changed = second.filter { reading in
            guard let old = before["\(reading.category.rawValue)/\(reading.name)"] else { return false }
            return old != reading.value
        }.count
        return Inventory(source: source, failure: nil, openSeconds: openSeconds, readings: second, changed: changed)
    }
}

/// `list`: every reading each interface gives, with the interface used.
enum ListCommand {
    static func run(_ options: Options) {
        printMachine()
        for source in selectedSources(options) {
            let inventory = Inventory.take(source)
            printInventory(inventory, summary: options.has("summary"))
        }
    }

    static func printMachine() {
        let machine = MachineDescription.current()
        Out.section("Tested Mac")
        Out.row("model family", machine.family)
        Out.row("chip", machine.chip)
        Out.row("macOS", machine.macOS)
        Out.row("cores", machine.coreLevels.joined(separator: ", "))
        Out.row("battery", machine.hasBattery ? "yes" : "no")
        Out.row("proc_pid_rusage CPU time unit", RusageUnits.description)
    }

    static func printInventory(_ inventory: Inventory, summary: Bool) {
        let source = inventory.source
        Out.section("\(source.id): \(source.interface)")
        Out.row("documented", source.documentation.rawValue)
        Out.row("needs from the person", source.needs)
        if let failure = inventory.failure {
            Out.row("status", "unavailable: \(failure)")
            printExtras(source)
            return
        }
        Out.row("status", "available")
        Out.row("open (one-time)", milliseconds(inventory.openSeconds))
        Out.row("readings", "\(inventory.readings.count): \(inventory.countsByCategory)")
        Out.row("changed between two reads 1 s apart", inventory.changed)
        printExtras(source)
        guard !summary else { return }
        for reading in inventory.readings {
            let label = "[\(reading.category.rawValue)] \(reading.name)"
            Out.row(label, format(reading))
        }
    }

    static func format(_ reading: Reading) -> String {
        switch reading.unit {
        case "bytes": String(format: "%.2f GB", reading.value / 1_073_741_824)
        case "C", "V", "A", "W", "%": String(format: "%.2f %@", reading.value, reading.unit)
        case "rpm": String(format: "%.0f rpm", reading.value)
        default: String(format: "%g %@", reading.value, reading.unit)
        }
    }

    private static func printExtras(_ source: SensorSource) {
        if !source.costNote.isEmpty { Out.row("note", source.costNote) }
        switch source {
        case let smc as SMCSource where smc.fansOnly:
            Out.row("fans (FNum)", smc.fanCount().map(String.init) ?? "key missing")
        case let smc as SMCSource:
            Out.row("keys in the SMC", smc.totalKeys)
            Out.row("enumerating every key (one-time)", String(format: "%.2f s", smc.enumerationSeconds))
            let types = smc.typeCounts.sorted { $0.value > $1.value }.prefix(10)
                .map { "'\($0.key)' \($0.value)" }.joined(separator: ", ")
            Out.row("value types, most common", types)
            Out.row("fans (FNum)", smc.fanCount().map(String.init) ?? "key missing")
        case let hid as HIDSensorSource:
            Out.row("services that returned no value", hid.servicesWithoutValue)
        case let report as IOReportSource:
            let overview = report.overview()
            Out.row("channel groups, channels", "\(overview.groups) groups, \(overview.channels) channels")
            Out.row("channels with a temperature unit", overview.temperatureChannels)
            for entry in overview.shown {
                let units = entry.units.joined(separator: " ")
                Out.row("group \"\(entry.group)\"", "\(entry.channels) channels\(units.isEmpty ? "" : ", units \(units)")")
            }
            Out.note("(other group names are not printed: some carry device or network identifiers)")
        case let thermal as PMThermalSource:
            Out.row("calls", thermal.lastStatus)
        case let power as PowerSourcesSource:
            Out.row("keys published (names only)", power.publishedKeys.joined(separator: ", "))
        default:
            break
        }
    }
}

func selectedSources(_ options: Options) -> [SensorSource] {
    let sources = allSources()
    guard let wanted = options.values["source"] else { return sources }
    let ids = Set(wanted.split(separator: ",").map(String.init))
    let chosen = sources.filter { ids.contains($0.id) }
    if chosen.isEmpty {
        print("unknown source; one of: \(sources.map(\.id).joined(separator: ", "))")
        exit(64)
    }
    return chosen
}
