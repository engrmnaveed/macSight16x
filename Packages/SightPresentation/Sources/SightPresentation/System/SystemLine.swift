// SPDX-License-Identifier: Apache-2.0

import SightUI
import SightVitals

/// One line of System's charts (B16, B17): its source, its metric and the unit it is drawn in.
enum SystemLine: CaseIterable, Sendable {
    /// `cpu.usage`, the CPU panel's line, and the CPU detail's big number and peak.
    case cpuUsage
    /// `cpu.user`, the CPU detail's solid line.
    case cpuUser
    /// `cpu.system`, the CPU detail's dashed line.
    case cpuSystem
    /// `memory.used.share`, the memory panel's line.
    case memoryShare
    /// `network.received.rate`, the network panel's solid line.
    case received
    /// `network.sent.rate`, the network panel's dashed line.
    case sent
    /// `disk.io.read.rate`, the disk panel's solid line.
    case diskRead
    /// `disk.io.write.rate`, the disk panel's dashed line.
    case diskWrite
    /// `battery.charge`, the battery panel's line.
    case batteryCharge

    /// The source that reads it.
    var source: MetricSourceID {
        switch self {
        case .cpuUsage, .cpuUser, .cpuSystem: CPUFacts.source
        case .memoryShare: MemoryFacts.source
        case .received, .sent: NetworkMetrics.source
        case .diskRead, .diskWrite: DiskIOMetrics.source
        case .batteryCharge: BatteryMetric.source
        }
    }

    /// Its metric's name.
    var name: MetricName {
        switch self {
        case .cpuUsage: CPUMetric.usage
        case .cpuUser: CPUMetric.user
        case .cpuSystem: CPUMetric.system
        case .memoryShare: MemoryMetric.usedShare
        case .received: NetworkMetrics.receivedRate
        case .sent: NetworkMetrics.sentRate
        case .diskRead: DiskIOMetrics.readRate
        case .diskWrite: DiskIOMetrics.writeRate
        case .batteryCharge: BatteryMetric.charge
        }
    }

    /// Its metric: none of these has an instance.
    var metric: MetricID {
        MetricID(name)
    }

    /// The unit its values are in, which decides which of them can be right (`VitalUnit.value(of:)`).
    var unit: VitalUnit {
        switch self {
        case .cpuUsage, .cpuUser, .cpuSystem, .memoryShare, .batteryCharge: .fraction
        case .received, .sent, .diskRead, .diskWrite: .bytesPerSecond
        }
    }
}
