// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import Metal
import notify

// Sources that use only documented interfaces: functions in Apple's public headers, with the
// meaning of their values written down there or in Apple's documentation.

/// `ProcessInfo.thermalState` (Foundation). Four levels, no temperature.
final class ThermalStateSource: SensorSource {
    let id = "thermal-state"
    let interface = "ProcessInfo.thermalState"
    let documentation = Documentation.documented

    func open() -> String? { nil }

    func sample() -> [Reading] {
        let state = ProcessInfo.processInfo.thermalState
        let label = switch state {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
        return [Reading(category: .thermalLevel, name: "thermal state", value: Double(state.rawValue), unit: label)]
    }
}

/// The thermal pressure level posted through notify(3), declared in <libkern/OSThermalNotification.h>.
final class ThermalPressureSource: SensorSource {
    let id = "thermal-pressure"
    let interface = "notify(3) kOSThermalNotificationPressureLevelName"
    let documentation = Documentation.documented
    private var token: Int32 = 0

    func open() -> String? {
        let status = notify_register_check(kOSThermalNotificationPressureLevelName, &token)
        return status == NOTIFY_STATUS_OK ? nil : "notify_register_check failed: \(status)"
    }

    func sample() -> [Reading] {
        var state: UInt64 = 0
        guard notify_get_state(token, &state) == NOTIFY_STATUS_OK else { return [] }
        let label = switch state {
        case 0: "nominal"
        case 1: "moderate"
        case 2: "heavy"
        case 3: "trapping"
        case 4: "sleeping"
        default: "level \(state)"
        }
        return [Reading(category: .thermalLevel, name: "thermal pressure", value: Double(state), unit: label)]
    }
}

/// `IOPMGetThermalWarningLevel` and `IOPMCopyCPUPowerStatus`, declared in <IOKit/pwr_mgt/IOPMLib.h>.
final class PMThermalSource: SensorSource {
    let id = "iopm-thermal"
    let interface = "IOPMGetThermalWarningLevel, IOPMCopyCPUPowerStatus"
    let documentation = Documentation.documented
    private(set) var lastStatus = ""

    func open() -> String? {
        var level: UInt32 = 0
        let warning = IOPMGetThermalWarningLevel(&level)
        var power: Unmanaged<CFDictionary>?
        let cpu = IOPMCopyCPUPowerStatus(&power)
        power?.release()
        lastStatus = "thermal warning level: \(kernName(warning)); CPU power status: \(kernName(cpu))"
        if warning != kIOReturnSuccess, cpu != kIOReturnSuccess {
            return "both calls fail: \(lastStatus)"
        }
        return nil
    }

    func sample() -> [Reading] {
        var readings: [Reading] = []
        var level: UInt32 = 0
        if IOPMGetThermalWarningLevel(&level) == kIOReturnSuccess {
            readings.append(Reading(
                category: .thermalLevel, name: "thermal warning level", value: Double(level), unit: "level"
            ))
        }
        var power: Unmanaged<CFDictionary>?
        if IOPMCopyCPUPowerStatus(&power) == kIOReturnSuccess, let status = power?.takeRetainedValue() as? [String: Any] {
            for (key, value) in status {
                if let number = cfNumber(value) {
                    readings.append(Reading(category: .thermalLevel, name: sanitized(key), value: number, unit: "%"))
                }
            }
        }
        return readings
    }
}

/// `IOPSCopyPowerSourcesInfo` and `IOPSCopyExternalPowerAdapterDetails`, declared in
/// <IOKit/ps/IOPowerSources.h>, with the keys documented in <IOKit/ps/IOPSKeys.h>.
final class PowerSourcesSource: SensorSource {
    let id = "power-sources"
    let interface = "IOPSCopyPowerSourcesInfo (Voltage, Current, Temperature keys), IOPSCopyExternalPowerAdapterDetails"
    let documentation = Documentation.documented
    let costNote = "answered by the power management daemon (powerd)"
    let servingDaemon: String? = "powerd"

    /// Names of the keys the power sources publish (names only, never values), sorted.
    private(set) var publishedKeys: [String] = []

    func open() -> String? {
        IOPSCopyPowerSourcesInfo() == nil ? "IOPSCopyPowerSourcesInfo returned nothing" : nil
    }

    func sample() -> [Reading] {
        var readings: [Reading] = []
        var keys = Set<String>()
        defer { publishedKeys = keys.sorted() }
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for source in list {
                guard let description = IOPSGetPowerSourceDescription(blob, source)?
                    .takeUnretainedValue() as? [String: Any] else { continue }
                keys.formUnion(description.keys.map { sanitized($0, limit: 32) })
                // kIOPSVoltageKey (mV), kIOPSCurrentKey (mA), kIOPSTemperatureKey (degrees C).
                let voltage = cfNumber(description["Voltage"])
                let current = cfNumber(description["Current"])
                if let voltage {
                    readings.append(Reading(category: .voltage, name: "battery voltage", value: voltage / 1000, unit: "V"))
                }
                if let current {
                    readings.append(Reading(category: .current, name: "battery current", value: current / 1000, unit: "A"))
                }
                if let voltage, let current {
                    readings.append(Reading(
                        category: .power, name: "battery power (V x I)", value: voltage * current / 1_000_000, unit: "W"
                    ))
                }
                if let temperature = cfNumber(description["Temperature"]) {
                    readings.append(Reading(
                        category: .temperature, name: "battery temperature", value: temperature, unit: "C"
                    ))
                }
            }
        }
        if let adapter = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any],
           let watts = cfNumber(adapter["Watts"]) {
            // kIOPSPowerAdapterWattsKey: the adapter's rating, not what is being drawn.
            readings.append(Reading(category: .power, name: "power adapter rating", value: watts, unit: "W"))
        }
        return readings
    }
}

/// Metal device properties (documented). They describe capacity, not use.
final class MetalSource: SensorSource {
    let id = "metal"
    let interface = "MTLCopyAllDevices: recommendedMaxWorkingSetSize, currentAllocatedSize"
    let documentation = Documentation.documented
    private var devices: [any MTLDevice] = []

    func open() -> String? {
        devices = MTLCopyAllDevices()
        return devices.isEmpty ? "no Metal device" : nil
    }

    func sample() -> [Reading] {
        devices.flatMap { device in
            [
                Reading(
                    category: .gpu, name: "recommended working set (capacity)",
                    value: Double(device.recommendedMaxWorkingSetSize), unit: "bytes"
                ),
                Reading(
                    category: .gpu, name: "allocated by this process only",
                    value: Double(device.currentAllocatedSize), unit: "bytes"
                ),
            ]
        }
    }
}
