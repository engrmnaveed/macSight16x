// SPDX-License-Identifier: Apache-2.0

import SightUI
import SightVitals

/// What System's feed reads for each page (docs/engineering/views.md §11): only what the page shows, so a page that
/// cannot be seen costs nothing.
extension SystemRoute {
    /// The chart lines the page draws: the overview's seven (B16), or the CPU detail's usage, user and system time
    /// (B17), whose user and system time are its chart and whose usage is its big number and its peak.
    var lines: [SystemLine] {
        switch self {
        case .overview: [.cpuUsage, .memoryShare, .received, .sent, .diskRead, .diskWrite, .batteryCharge]
        case .cpu: [.cpuUsage, .cpuUser, .cpuSystem]
        }
    }

    /// The sources the page shows, and claims while it can be seen (`SystemPresence`).
    var sources: Set<MetricSourceID> {
        switch self {
        case .overview: SystemPresence.overviewSources
        case .cpu: SystemPresence.cpuDetailSources
        }
    }

    /// The sources whose reads make one of the page's wakeups: those it shows that are read every second while
    /// watched. Disk space (every 10 seconds) and the battery (every 5) are read on their own rules and come in at the
    /// next wakeup.
    var wakeupSources: Set<MetricSourceID> {
        switch self {
        case .overview: [CPUFacts.source, MemoryFacts.source, NetworkMetrics.source, DiskIOMetrics.source]
        case .cpu: [CPUFacts.source]
        }
    }
}
