// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import IOKit

// PARTLY DOCUMENTED. Reading a property of an IORegistry entry is a documented call
// (`IORegistryEntryCreateCFProperty` in <IOKit/IOKitLib.h>). The class names and property
// names below are not documented anywhere: they were found by listing the registry with
// `ioreg` on this Mac, and their units were inferred from their values. Apple can rename or
// remove any of them in an update without notice.

/// The battery's registry entry, `AppleSmartBattery`. Reads only the named keys below,
/// never the whole entry: the entry also holds serial numbers, which the probe must not read.
final class BatteryRegistrySource: SensorSource {
    let id = "battery-registry"
    let interface = "IORegistry AppleSmartBattery: Voltage, Amperage, Temperature, PowerTelemetryData"
    let documentation = Documentation.partly
    private var battery: io_object_t = 0

    func open() -> String? {
        battery = matchingServices(className: "AppleSmartBattery").first ?? 0
        return battery == 0 ? "no AppleSmartBattery entry (no battery)" : nil
    }

    func sample() -> [Reading] {
        var readings: [Reading] = []
        func add(_ category: Category, _ name: String, _ value: Double?, _ scale: Double, _ unit: String) {
            if let value { readings.append(Reading(category: category, name: name, value: value * scale, unit: unit)) }
        }
        add(.voltage, "Voltage", cfNumber(registryProperty(battery, "Voltage")), 0.001, "V")
        add(.current, "Amperage", cfNumber(registryProperty(battery, "Amperage")), 0.001, "A")
        add(.current, "InstantAmperage", cfNumber(registryProperty(battery, "InstantAmperage")), 0.001, "A")
        // Older Macs published these in hundredths of a degree. Absent on some current ones.
        add(.temperature, "Temperature", cfNumber(registryProperty(battery, "Temperature")), 0.01, "C")
        add(.temperature, "VirtualTemperature", cfNumber(registryProperty(battery, "VirtualTemperature")), 0.01, "C")
        if let telemetry = registryProperty(battery, "PowerTelemetryData") as? [String: Any] {
            add(.power, "SystemPowerIn", cfNumber(telemetry["SystemPowerIn"]), 0.001, "W")
            add(.power, "SystemLoad", cfNumber(telemetry["SystemLoad"]), 0.001, "W")
            add(.power, "BatteryPower", cfNumber(telemetry["BatteryPower"]), 0.001, "W")
            add(.power, "AdapterEfficiencyLoss", cfNumber(telemetry["AdapterEfficiencyLoss"]), 0.001, "W")
            add(.voltage, "SystemVoltageIn", cfNumber(telemetry["SystemVoltageIn"]), 0.001, "V")
            add(.current, "SystemCurrentIn", cfNumber(telemetry["SystemCurrentIn"]), 0.001, "A")
        }
        return readings
    }
}

/// The GPU's registry entry (class `IOAccelerator`), property `PerformanceStatistics`.
final class GPURegistrySource: SensorSource {
    let id = "gpu-registry"
    let interface = "IORegistry IOAccelerator: PerformanceStatistics"
    let documentation = Documentation.partly
    private var accelerators: [io_object_t] = []

    func open() -> String? {
        accelerators = matchingServices(className: "IOAccelerator")
        return accelerators.isEmpty ? "no IOAccelerator entry" : nil
    }

    func sample() -> [Reading] {
        var readings: [Reading] = []
        for accelerator in accelerators {
            if let cores = cfNumber(registryProperty(accelerator, "gpu-core-count")) {
                readings.append(Reading(category: .gpu, name: "gpu-core-count", value: cores, unit: "cores"))
            }
            guard let stats = registryProperty(accelerator, "PerformanceStatistics") as? [String: Any] else { continue }
            for key in ["Device Utilization %", "Renderer Utilization %", "Tiler Utilization %"] {
                if let value = cfNumber(stats[key]) {
                    readings.append(Reading(category: .gpu, name: key, value: value, unit: "%"))
                }
            }
            for key in ["In use system memory", "Alloc system memory"] {
                if let value = cfNumber(stats[key]) {
                    readings.append(Reading(category: .gpu, name: key, value: value, unit: "bytes"))
                }
            }
        }
        return readings
    }
}

/// GPU time per client: children of the accelerator entry that carry an `AppUsage` array with
/// `accumulatedGPUTime`. The creator of each client is recorded by the system as "pid N, name".
/// The probe keeps only the pid count and never prints a process name.
final class GPUClientsSource: SensorSource {
    let id = "gpu-clients"
    let interface = "IORegistry IOAccelerator children: AppUsage accumulatedGPUTime, IOUserClientCreator"
    let documentation = Documentation.partly
    private var accelerators: [io_object_t] = []
    private var previous: [UInt64: Double] = [:]
    private var previousTime = 0.0

    func open() -> String? {
        accelerators = matchingServices(className: "IOAccelerator")
        guard !accelerators.isEmpty else { return "no IOAccelerator entry" }
        _ = sample()
        return nil
    }

    func sample() -> [Reading] {
        var totals: [UInt64: Double] = [:]
        var pids = Set<Int>()
        for accelerator in accelerators {
            var iterator: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(accelerator, kIOServicePlane, &iterator) == KERN_SUCCESS else {
                continue
            }
            while case let child = IOIteratorNext(iterator), child != 0 {
                defer { IOObjectRelease(child) }
                guard let usage = registryProperty(child, "AppUsage") as? [[String: Any]] else { continue }
                var entryID: UInt64 = 0
                IORegistryEntryGetRegistryEntryID(child, &entryID)
                totals[entryID] = usage.compactMap { cfNumber($0["accumulatedGPUTime"]) }.reduce(0, +)
                if let creator = registryProperty(child, "IOUserClientCreator") as? String,
                   let pid = Self.pid(fromCreator: creator) {
                    pids.insert(pid)
                }
            }
            IOObjectRelease(iterator)
        }
        let now = monotonicSeconds()
        var busy = 0.0
        for (entry, total) in totals {
            if let before = previous[entry] { busy += max(0, total - before) }
        }
        let elapsed = now - previousTime
        var readings = [
            Reading(category: .gpu, name: "clients with GPU time", value: Double(totals.count), unit: "clients"),
            Reading(category: .gpu, name: "processes with GPU time", value: Double(pids.count), unit: "processes"),
        ]
        if previousTime > 0, elapsed > 0 {
            // accumulatedGPUTime behaves as nanoseconds on this Mac (it tracks wall time).
            readings.append(Reading(
                category: .gpu, name: "GPU time of all clients, share of interval",
                value: 100 * busy / (elapsed * 1e9), unit: "%"
            ))
        }
        previous = totals
        previousTime = now
        return readings
    }

    /// "pid 123, name" -> 123. Only the number is kept.
    static func pid(fromCreator creator: String) -> Int? {
        guard creator.hasPrefix("pid ") else { return nil }
        let digits = creator.dropFirst(4).prefix { $0.isNumber }
        return Int(digits)
    }
}
