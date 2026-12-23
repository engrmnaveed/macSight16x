// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightUI
import SightVitals

/// What System's feed reads for each page (docs/engineering/views.md §11): only what the page shows, so a page that
/// cannot be seen costs nothing.
extension SystemRoute {
    /// The chart lines the page draws: the overview's nine (B16), or the CPU detail's usage, user and system time
    /// (B17), whose user and system time are its chart and whose usage is its big number and its peak.
    var lines: [SystemLine] {
        switch self {
        case .overview:
            [
                .cpuUsage, .memoryShare, .received, .sent, .diskRead, .diskWrite, .batteryCharge, .hottestTemperature,
                .gpuUsage,
            ]
        case .cpu: [.cpuUsage, .cpuUser, .cpuSystem]
        }
    }

    /// Whether the page shows the power of the parts of the chip at a depth: the overview from 4×.
    func showsPartPower(at depth: Depth) -> Bool {
        self == .overview && depth >= .detail
    }

    /// The sources the page shows at a depth, and claims while it can be seen (`SystemPresence`).
    func sources(at depth: Depth) -> Set<MetricSourceID> {
        switch self {
        case .overview:
            showsPartPower(at: depth)
                ? SystemPresence.overviewSources.union([SystemPresence.partPowerSource])
                : SystemPresence.overviewSources
        case .cpu: SystemPresence.cpuDetailSources
        }
    }

    /// The sources whose reads make one of the page's wakeups: those macOS documents that the page shows and that are
    /// read every second while watched. Disk space (every 10 seconds) and the battery (every 5) are read on their own
    /// rules and come in at the next wakeup. So do the temperatures, the fans, the GPU and the parts' power, however
    /// often they are read: a wakeup is complete once each of these sources has answered, and one that macOS does not
    /// document must never hold up the page.
    var wakeupSources: Set<MetricSourceID> {
        switch self {
        case .overview: [CPUFacts.source, MemoryFacts.source, NetworkMetrics.source, DiskIOMetrics.source]
        case .cpu: [CPUFacts.source]
        }
    }
}
