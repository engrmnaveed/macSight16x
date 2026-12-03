// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// `watch`: a few headline readings side by side, every few seconds, to see which ones are live
/// and whether the interfaces agree. Run it while the Mac goes from idle to busy and back.
enum WatchCommand {
    static func run(_ options: Options) {
        let seconds = options.double("seconds", default: 60)
        let interval = options.double("interval", default: 5)
        let thermal = ThermalStateSource()
        let pressure = ThermalPressureSource()
        let hid = HIDSensorSource(kind: .temperature)
        let smc = SMCSource()
        let battery = BatteryRegistrySource()
        let gpu = GPURegistrySource()
        let report = IOReportSource()
        let sources: [SensorSource] = [thermal, pressure, hid, smc, battery, gpu, report]
        let open = sources.filter { $0.open() == nil }
        print("t (s) | state, pressure | HID die max / battery (C) | SMC T max (C) | fans (rpm) | "
            + "system in (W) | CPU, GPU energy (W) | GPU util, residency (%)")
        let origin = monotonicSeconds()
        while monotonicSeconds() - origin < seconds {
            let readings = open.flatMap { $0.sample() }
            func value(_ name: String) -> Double? { readings.first { $0.name == name }?.value }
            func maximum(_ category: Category, prefix: String) -> Double? {
                readings.filter { $0.category == category && $0.name.hasPrefix(prefix) && $0.value > 0 }
                    .map(\.value).max()
            }
            func text(_ value: Double?, _ format: String = "%.1f") -> String {
                value.map { String(format: format, $0) } ?? "-"
            }
            let line = [
                String(format: "%5.0f", monotonicSeconds() - origin),
                "\(text(value("thermal state"), "%.0f")), \(text(value("thermal pressure"), "%.0f"))",
                "\(text(maximum(.temperature, prefix: "PMU tdie"))) / \(text(maximum(.temperature, prefix: "gas gauge")))",
                text(readings.filter { $0.category == .temperature && $0.name.hasPrefix("T") }.map(\.value).max()),
                "\(text(value("F0Ac"), "%.0f")) \(text(value("F1Ac"), "%.0f"))",
                text(value("SystemPowerIn"), "%.2f"),
                "\(text(value("CPU Energy"), "%.2f")), \(text(value("GPU Energy"), "%.2f"))",
                "\(text(value("Device Utilization %"), "%.0f")), \(text(value("GPUPH active residency"), "%.0f"))",
            ]
            print(line.joined(separator: " | "))
            Thread.sleep(forTimeInterval: interval)
        }
    }
}
